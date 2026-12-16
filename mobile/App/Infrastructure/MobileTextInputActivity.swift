#if os(iOS)
import Foundation
import Observation
import UIKit

/// Tracks input activity without inspecting text, selection, or marked text.
@MainActor
@Observable
final class MobileTextInputActivity {
    private(set) var isEditing = false {
        didSet {
            if oldValue != isEditing { updateImportDeferral() }
        }
    }

    // Suspend an already scheduled main-actor job in the UIKit callback itself,
    // before SwiftUI's next body/onChange pass can run.
    @ObservationIgnored var onImportDeferralChange: (@MainActor (Bool) -> Void)? {
        didSet { updateImportDeferral() }
    }
    @ObservationIgnored var sceneIsActive = true {
        didSet { if oldValue != sceneIsActive { updateImportDeferral() } }
    }

    @ObservationIgnored private let center: NotificationCenter
    @ObservationIgnored private let applicationIsActive: @MainActor () -> Bool
    @ObservationIgnored private let currentTextInput: @MainActor () -> UIView?
    @ObservationIgnored private let focusTransitionDelay: Duration
    @ObservationIgnored private var observers: [MobileTextInputNotificationObserver] = []
    @ObservationIgnored private var pendingEnd: Swift.Task<Void, Never>?
    @ObservationIgnored private weak var activeInput: UIView?
    @ObservationIgnored private var isSuspended = false {
        didSet { if oldValue != isSuspended { updateImportDeferral() } }
    }

    private func updateImportDeferral() {
        // Keyboard dismissal may arrive before the scene phase changes.
        onImportDeferralChange?(isSuspended || !sceneIsActive || isEditing)
    }

    init(
        center: NotificationCenter = .default,
        applicationIsActive: @escaping @MainActor () -> Bool = {
            UIApplication.shared.applicationState == .active
        },
        currentTextInput: (@MainActor () -> UIView?)? = nil,
        focusTransitionDelay: Duration = .milliseconds(100)
    ) {
        self.center = center
        self.applicationIsActive = applicationIsActive
        self.currentTextInput = currentTextInput ?? Self.findCurrentTextInput
        self.focusTransitionDelay = focusTransitionDelay
    }

    deinit { pendingEnd?.cancel() }

    func start() {
        guard observers.isEmpty else { refresh(); return }
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            observe(name) { [weak self] in self?.didBeginEditing($0) }
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            observe(name) { [weak self] in self?.didEndEditing($0) }
        }
        observe(UIResponder.keyboardWillShowNotification) { [weak self] _ in
            guard let self, !isSuspended, applicationIsActive() else { return }
            beginEditing(currentTextInput())
        }
        observe(UIResponder.keyboardDidHideNotification) { [weak self] _ in
            self?.scheduleEnd()
        }
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            observe(name) { [weak self] _ in self?.suspend() }
        }
        observe(UIApplication.didBecomeActiveNotification) { [weak self] _ in self?.refresh() }
        refresh()
    }

    func stop() {
        observers.removeAll()
        suspend()
    }

    /// Covers a responder that survived backgrounding or was focused before start().
    func refresh() {
        guard !observers.isEmpty else { return }
        guard applicationIsActive() else { suspend(); return }
        if let input = currentTextInput() {
            // Restore the responder before lifting suspension to avoid a false idle gap.
            beginEditing(input)
            isSuspended = false
        } else {
            isSuspended = false
            scheduleEnd()
        }
    }

    private func didBeginEditing(_ notification: Notification) {
        guard !isSuspended, applicationIsActive(),
              let input = notification.object as? UIView,
              input is UITextField || input is UITextView else { return }
        beginEditing(input)
    }

    private func didEndEditing(_ notification: Notification) {
        guard let input = notification.object as? UIView else { return }
        // A former field can finish ending after the next field has begun.
        if let activeInput, activeInput !== input { return }
        activeInput = nil
        scheduleEnd()
    }

    private func beginEditing(_ input: UIView?) {
        pendingEnd?.cancel()
        pendingEnd = nil
        activeInput = input
        isEditing = true
    }

    private func scheduleEnd() {
        guard !isSuspended, isEditing else { return }
        pendingEnd?.cancel()
        // Field-to-field focus changes emit end before begin. Do not expose a
        // false gap that lets import work resume between those notifications.
        let delay = focusTransitionDelay
        pendingEnd = Swift.Task { @MainActor [weak self] in
            do { try await Swift.Task.sleep(for: delay) } catch { return }
            guard !Swift.Task.isCancelled, let self, !observers.isEmpty else { return }
            pendingEnd = nil
            guard applicationIsActive(), !isSuspended else { suspend(); return }
            activeInput = currentTextInput()
            // A hardware keyboard may keep its responder when the onscreen
            // keyboard hides. Only responder identity/state is inspected.
            isEditing = activeInput != nil
        }
    }

    private func suspend() {
        pendingEnd?.cancel()
        pendingEnd = nil
        activeInput = nil
        isSuspended = true
        isEditing = false
    }

    private func observe(
        _ name: Notification.Name,
        handler: @escaping @MainActor @Sendable (Notification) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { notification in
            // UIKit and this queue deliver on the main thread; Notification does
            // not leave this callback or cross an actor boundary.
            nonisolated(unsafe) let mainThreadNotification = notification
            MainActor.assumeIsolated { handler(mainThreadNotification) }
        }
        observers.append(MobileTextInputNotificationObserver(center: center, token: token))
    }

    private static func findCurrentTextInput() -> UIView? {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        where scene.activationState == .foregroundActive {
            for window in scene.windows where !window.isHidden {
                if let input = firstTextInput(in: window) { return input }
            }
        }
        return nil
    }

    private static func firstTextInput(in view: UIView) -> UIView? {
        if view.isFirstResponder, view is UITextField || view is UITextView { return view }
        for child in view.subviews {
            if let input = firstTextInput(in: child) { return input }
        }
        return nil
    }
}

private final class MobileTextInputNotificationObserver: @unchecked Sendable {
    private let center: NotificationCenter
    private let token: any NSObjectProtocol

    init(center: NotificationCenter, token: any NSObjectProtocol) {
        self.center = center
        self.token = token
    }

    deinit { center.removeObserver(token) }
}
#endif
