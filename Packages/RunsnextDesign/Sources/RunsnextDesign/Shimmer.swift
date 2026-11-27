import SwiftUI

/// Sweeps a bright band across a running branch's name. Paused while the surface is hidden, and
/// a still muted color under Reduce Motion.
struct Shimmer: ViewModifier {
    var active: Bool
    var paused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let period: TimeInterval = 1.8
    private let sweepShare: CGFloat = 0.72
    private let bandWidth: CGFloat = 0.7

    func body(content: Content) -> some View {
        if !active {
            content
        } else if reduceMotion || paused {
            content.foregroundStyle(Palette.textMuted)
        } else {
            content
                .hidden()
                .overlay(
                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { timeline in
                            let elapsed = timeline.date.timeIntervalSinceReferenceDate
                            ZStack {
                                Palette.textMuted
                                Palette.text
                                    .mask(
                                        LinearGradient(
                                            gradient: Gradient(colors: [.clear, .black.opacity(0.35), .black, .black.opacity(0.35), .clear]),
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                        .frame(width: w * bandWidth)
                                        .offset(x: offset(at: elapsed, width: w))
                                    )
                            }
                            .mask(content)
                        }
                    }
                    .allowsHitTesting(false)
                )
        }
    }

    private func offset(at elapsed: TimeInterval, width: CGFloat) -> CGFloat {
        let cycle = CGFloat(elapsed.truncatingRemainder(dividingBy: period) / period)
        let travel = min(cycle / sweepShare, 1)
        let eased = travel * travel * (3 - 2 * travel)
        let edge = width * (1 + bandWidth) / 2
        return -edge + eased * edge * 2
    }
}

public extension View {
    func shimmering(active: Bool, paused: Bool) -> some View {
        modifier(Shimmer(active: active, paused: paused))
    }
}
