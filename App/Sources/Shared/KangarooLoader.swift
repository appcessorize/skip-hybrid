// From Podcastappnew (Feb 2026).

import SwiftUI

/// Kangaroo emoji hopping across the screen in a loop — used as a loading animation during transcription.
struct KangarooLoadingView: View {

    var label = "Loading"
    var iconSize: CGFloat = 54
    var hops: CGFloat = 4
    var duration: Double = 1.6
    var maxJumpHeight: CGFloat = 44
    var baselineRatio: CGFloat = 0.55

    @State private var startDate: Date?
    @State private var dotCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let now = timeline.date
                let elapsed = startDate.map { now.timeIntervalSince($0) } ?? 0
                let t = CGFloat(elapsed.truncatingRemainder(dividingBy: duration) / duration)

                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height

                    let x = lerp(from: -iconSize, to: w + iconSize, t: t)

                    let hop = abs(sin(.pi * hops * t))

                    let baseline = h * baselineRatio
                    let jumpHeight = min(h * 0.22, maxJumpHeight)
                    let y = baseline - jumpHeight * hop

                    let stretch: CGFloat = 1 + (0.10 * hop)
                    let squash: CGFloat = 1 - (0.08 * hop)

                    let alpha = edgeOpacity(t)

                    // Shadow on the ground
                    Ellipse()
                        .fill(.black.opacity(0.13 * alpha * (1 - hop * 0.6)))
                        .frame(width: iconSize * 0.5 * (1 - hop * 0.3), height: 6)
                        .position(x: x, y: baseline + iconSize * 0.35)

                    Text("🦘")
                        .font(.system(size: iconSize))
                        .scaleEffect(x: -squash, y: stretch) // negative x flips horizontally
                        .opacity(alpha)
                        .position(x: x, y: y)
                }
            }
            .frame(height: 90)

            // Animated "Loading..." text
            Text(label + String(repeating: ".", count: dotCount))
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
                .task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(500))
                        dotCount = (dotCount + 1) % 4
                    }
                }
        }
        .frame(height: 120)
        .onAppear {
            startDate = Date()
        }
        .accessibilityLabel(label)
    }

    private func lerp(from: CGFloat, to: CGFloat, t: CGFloat) -> CGFloat {
        from + (to - from) * t
    }

    private func edgeOpacity(_ t: CGFloat) -> CGFloat {
        let fade: CGFloat = 0.06
        if t < fade { return max(0, t / fade) }
        if t > 1 - fade { return max(0, (1 - t) / fade) }
        return 1
    }
}
