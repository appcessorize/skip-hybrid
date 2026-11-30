import Foundation
@preconcurrency import AVFoundation
import UniformTypeIdentifiers

/// Lets AVPlayer play an episode while it is still downloading.
///
/// The player asks for byte ranges of a made-up URL; this answers them from
/// the file the one download stream is writing, and holds a request open until
/// the bytes it wants have arrived. So listening starts a few minutes in,
/// and it is still the same single file that is analysed for ads.
final class ProgressiveLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {

    private let queue = DispatchQueue(label: "skip.progressive-loader")
    private let files: [URL]            // the growing .part file, then its final name
    private let total: Int64
    private let contentType: String
    private let pathExtension: String
    private var available: Int64 = 0
    private var failed = false
    private var pending: [AVAssetResourceLoadingRequest] = []

    /// - Parameter files: where the bytes are, in the order to look (the
    ///   download renames its file when it finishes).
    init(files: [URL], total: Int64, pathExtension: String) {
        self.files = files
        self.total = total
        self.pathExtension = pathExtension
        self.contentType = UTType(filenameExtension: pathExtension)?.identifier ?? UTType.mp3.identifier
    }

    func makeAsset() -> AVURLAsset {
        let asset = AVURLAsset(url: URL(string: "skip-progressive://episode/audio.\(pathExtension)")!)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    /// Bytes on disk so far.
    func update(available bytes: Int64) {
        queue.async {
            self.available = max(self.available, min(bytes, self.total))
            self.drain()
        }
    }

    /// The download died: fail whatever the player is waiting for.
    func fail() {
        queue.async {
            self.failed = true
            for r in self.pending { r.finishLoading(with: URLError(.networkConnectionLost)) }
            self.pending = []
        }
    }

    // MARK: AVAssetResourceLoaderDelegate (called on `queue`)

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        guard !failed else { return false }
        pending.append(request)
        drain()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel request: AVAssetResourceLoadingRequest) {
        pending.removeAll { $0 === request }
    }

    private func drain() {
        guard !pending.isEmpty else { return }
        let handle = files.lazy.compactMap { try? FileHandle(forReadingFrom: $0) }.first
        defer { try? handle?.close() }

        pending.removeAll { request in
            if let info = request.contentInformationRequest {
                info.contentType = contentType
                info.contentLength = total
                info.isByteRangeAccessSupported = true
            }
            guard let data = request.dataRequest else {
                request.finishLoading()
                return true
            }
            let end = data.requestsAllDataToEndOfResource
                ? total : min(total, data.requestedOffset + Int64(data.requestedLength))
            var offset = data.currentOffset
            let upTo = min(end, available)

            while offset < upTo, let handle {
                let count = Int(min(upTo - offset, 256 * 1024))
                guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
                      let chunk = try? handle.read(upToCount: count), !chunk.isEmpty else { break }
                data.respond(with: chunk)
                offset += Int64(chunk.count)
            }
            if offset >= end {
                request.finishLoading()
                return true
            }
            return false            // wait for more of the download
        }
    }
}
