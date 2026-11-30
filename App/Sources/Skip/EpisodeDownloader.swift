import Foundation

/// Downloads one episode to disk as a single HTTP stream, reporting bytes as
/// they land.
///
/// One stream, on purpose. Podcast hosts stitch dynamic ads in per request, so
/// two requests for the same enclosure can carry different ads of different
/// lengths. Playback and analysis therefore both use this one file: the ad
/// times found in it are times in the audio the listener actually hears.
final class EpisodeDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {

    enum Event: Sendable {
        case progress(bytes: Int64, total: Int64?)
        case finished(URL)
        case failed(String)
    }

    let destination: URL
    private let partial: URL
    private var handle: FileHandle?
    private var written: Int64 = 0
    private var total: Int64?
    private var session: URLSession?
    private var continuation: AsyncStream<Event>.Continuation?
    private let lock = NSLock()
    /// Where the bytes actually come from, after redirects. A resume asks this
    /// same address for the rest, so it continues the same stitched file.
    private var resolvedURL: URL?
    private var resuming = false
    private var retries = 0
    private let maxRetries = 4

    init(destination: URL) {
        self.destination = destination
        self.partial = destination.appendingPathExtension("part")
    }

    /// The bytes written so far; readable while the download is running.
    var partialURL: URL { partial }

    func start(_ url: URL) -> AsyncStream<Event> {
        AsyncStream { continuation in
            self.continuation = continuation
            try? FileManager.default.removeItem(at: partial)
            FileManager.default.createFile(atPath: partial.path, contents: nil)
            handle = try? FileHandle(forWritingTo: partial)

            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 45
            config.waitsForConnectivity = true
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            resolvedURL = url
            session.dataTask(with: request(url, from: 0)).resume()

            continuation.onTermination = { [weak self] reason in
                if case .cancelled = reason { self?.cancel() }
            }
        }
    }

    private func request(_ url: URL, from offset: Int64) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue("Skip/1.0", forHTTPHeaderField: "User-Agent")
        if offset > 0 { req.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        return req
    }

    func cancel() {
        session?.invalidateAndCancel()
        session = nil
        lock.withLock { try? handle?.close(); handle = nil }
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            continuation?.yield(.failed("Server returned HTTP \(http.statusCode)"))
            continuation?.finish()
            completionHandler(.cancel)
            return
        }
        if let url = response.url { resolvedURL = url }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if resuming, status == 206 {
            // The rest of the same file: keep appending. `total` is unchanged.
        } else if resuming {
            // The server ignored the range and is sending everything again.
            lock.withLock {
                try? handle?.truncate(atOffset: 0)
                try? handle?.seek(toOffset: 0)
                written = 0
            }
            total = response.expectedContentLength > 0 ? response.expectedContentLength : nil
        } else {
            total = response.expectedContentLength > 0 ? response.expectedContentLength : nil
        }
        resuming = false
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let bytes: Int64 = lock.withLock {
            handle?.write(data)
            written += Int64(data.count)
            return written
        }
        continuation?.yield(.progress(bytes: bytes, total: total))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // A stalled or dropped download picks up where it stopped instead of
        // failing: ask for the remaining bytes and keep writing the same file.
        if let error, (error as NSError).code != NSURLErrorCancelled,
           retries < maxRetries, let url = resolvedURL, self.session != nil {
            retries += 1
            resuming = true
            let from = lock.withLock { written }
            print("[Skip] download interrupted at \(from) bytes (\(error.localizedDescription)); resuming, try \(retries)")
            session.dataTask(with: request(url, from: from)).resume()
            return
        }
        lock.withLock { try? handle?.close(); handle = nil }
        if let error {
            if (error as NSError).code != NSURLErrorCancelled {
                continuation?.yield(.failed(error.localizedDescription))
            }
        } else {
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.moveItem(at: partial, to: destination)
                continuation?.yield(.finished(destination))
            } catch {
                continuation?.yield(.failed(error.localizedDescription))
            }
        }
        continuation?.finish()
        session.finishTasksAndInvalidate()
    }
}

/// Size of a leading ID3v2 tag, so a prefix is cut past the artwork some
/// shows embed there (The Daily's is 4 MB) rather than inside it.
func id3TagSize(of url: URL) -> Int64 {
    guard let h = try? FileHandle(forReadingFrom: url),
          let b = try? h.read(upToCount: 10), b.count == 10,
          b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 else { return 0 }
    let size = Int64(b[6]) << 21 | Int64(b[7]) << 14 | Int64(b[8]) << 7 | Int64(b[9])
    return size + 10
}
