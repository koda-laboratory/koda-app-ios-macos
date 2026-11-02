import SwiftUI

/// Swiping the week strip sideways changes week, like the ‹ › buttons: the strip follows the finger with some
/// resistance and, past the threshold, goes to the previous (right) or next (left) week. Vertical drags keep
/// scrolling the screen and taps keep selecting days.
private struct WeekSwipeModifier: ViewModifier {
    let onPrevious: () -> Void
    let onNext: () -> Void
    @State private var offset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far (or how fast, through the predicted end) a swipe must go to change week.
    private static let threshold: CGFloat = 60
    /// The strip moves this fraction of the finger, so it reads as a gesture rather than a scroll.
    private static let resistance: CGFloat = 0.45

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .opacity(1 - min(abs(offset) / 400, 0.35))
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { value in
                        guard Self.isHorizontal(value.translation) else { return }
                        offset = value.translation.width * Self.resistance
                    }
                    .onEnded { value in
                        let isHorizontal = Self.isHorizontal(value.translation)
                        let distance = value.predictedEndTranslation.width
                        if isHorizontal, distance <= -Self.threshold {
                            onNext()
                        } else if isHorizontal, distance >= Self.threshold {
                            onPrevious()
                        }
                        withAnimation(KodaMotion.animation(.snappy(duration: 0.25), reduceMotion: reduceMotion)) {
                            offset = 0
                        }
                    }
            )
            .accessibilityActions {
                Button("planning.week.previous", action: onPrevious)
                Button("planning.week.next", action: onNext)
            }
    }

    private static func isHorizontal(_ translation: CGSize) -> Bool {
        abs(translation.width) > abs(translation.height)
    }
}

extension View {
    /// Swipe right for the previous week and left for the next one.
    func weekSwipe(onPrevious: @escaping () -> Void, onNext: @escaping () -> Void) -> some View {
        modifier(WeekSwipeModifier(onPrevious: onPrevious, onNext: onNext))
    }
}
