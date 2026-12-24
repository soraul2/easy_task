#if os(iOS)
import PlanBaseCore
import SwiftUI
import UIKit

enum CalendarMonthSwipe {
    static func isHorizontal(_ movement: CGPoint) -> Bool {
        abs(movement.x) > abs(movement.y) * 1.25
    }

    /// A deliberate drag or a shorter flick can turn one page. A tiny, fast
    /// movement while tapping a date must not trigger a month change.
    static func step(translation: CGPoint, velocity: CGPoint, width: CGFloat) -> Int {
        guard width > 0, isHorizontal(translation) else { return 0 }
        let distance = abs(translation.x)
        let flick = distance >= 36 && abs(velocity.x) >= 550
            && translation.x.sign == velocity.x.sign && isHorizontal(velocity)
        guard distance >= width * 0.25 || flick else { return 0 }
        return translation.x < 0 ? 1 : -1
    }
}

/// Decline vertical pans before recognition so short screens can still scroll
/// through the weeks, and ordinary taps continue to reach the date cells.
private struct CalendarMonthPan: UIGestureRecognizerRepresentable {
    let action: (UIPanGestureRecognizer) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return CalendarMonthSwipe.isHorizontal(pan.velocity(in: pan.view))
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        action(recognizer)
    }
}

struct CalendarMonthPager<Page: View>: View {
    private enum Phase: Equatable {
        case idle
        case dragging
        case settling(UUID)
    }

    // Only this modifier needs the per-frame value. Keep date and event
    // layout outside the dependency on the finger's position.
    private struct PageOffset: ViewModifier {
        let origin: CGFloat
        @Binding var distance: CGFloat

        func body(content: Content) -> some View {
            content.offset(x: origin + distance)
        }
    }

    let month: Date
    let viewport: CGSize
    let onNavigate: (Date) -> Void
    @ViewBuilder var page: (Date) -> Page

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.planBaseContentIsActive) private var isActive
    @Environment(\.scenePhase) private var scenePhase
    @State private var neighbor: Date?
    @State private var offset: CGFloat = 0
    @State private var phase: Phase = .idle

    private var pages: [Date] {
        guard let neighbor, neighbor != month else { return [month] }
        return [month, neighbor]
    }

    var body: some View {
        ZStack {
            ForEach(pages, id: \.self) { date in
                let current = date == month
                let start: CGFloat = current ? 0 : (date < month ? -viewport.width : viewport.width)
                page(date)
                    .frame(width: viewport.width, height: viewport.height)
                    .overlay(alignment: date < month ? .trailing : .leading) {
                        if !current {
                            Rectangle().fill(AppTheme.border).frame(width: 1)
                        }
                    }
                    .accessibilityHidden(!current)
                    .allowsHitTesting(current && phase == .idle)
                    .modifier(PageOffset(origin: start, distance: $offset))
                    .transition(.identity)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .gesture(CalendarMonthPan(action: pan))
        .onChange(of: month) { reset() }
        .onChange(of: viewport) { reset() }
        .onChange(of: scenePhase) { reset() }
        .onChange(of: isActive) { reset() }
        .onDisappear { reset() }
    }

    private func pan(_ recognizer: UIPanGestureRecognizer) {
        guard isActive, scenePhase == .active, viewport.width > 0 else { return }
        if case .settling = phase { return }
        let translation = recognizer.translation(in: recognizer.view)
        switch recognizer.state {
        case .began, .changed:
            if recognizer.state == .began { phase = .dragging }
            guard phase == .dragging, !reduceMotion else { return }
            let distance = max(-viewport.width, min(translation.x, viewport.width))
            if distance != 0, neighbor == nil || offset == 0 || distance.sign != offset.sign {
                neighbor = DayKey.addingMonths(distance < 0 ? 1 : -1, to: month)
            }
            offset = distance
        case .ended:
            guard phase == .dragging else { return }
            let step = CalendarMonthSwipe.step(
                translation: translation, velocity: recognizer.velocity(in: recognizer.view), width: viewport.width
            )
            finish(step: step)
        case .cancelled, .failed:
            finish(step: 0)
        default:
            break
        }
    }

    private func finish(step: Int) {
        let destination = step == 0 ? nil : DayKey.addingMonths(step, to: month)
        guard !reduceMotion, offset != 0 else {
            reset()
            if let destination { onNavigate(destination) }
            return
        }
        if let destination { neighbor = destination }
        let id = UUID()
        phase = .settling(id)
        withAnimation(.easeOut(duration: 0.2), completionCriteria: .removed) {
            offset = -CGFloat(step) * viewport.width
        } completion: {
            // A header tap, deep link or resize may already have interrupted the swipe.
            guard phase == .settling(id) else { return }
            reset()
            if let destination { onNavigate(destination) }
        }
    }

    private func reset() {
        phase = .idle
        neighbor = nil
        offset = 0
    }
}
#endif
