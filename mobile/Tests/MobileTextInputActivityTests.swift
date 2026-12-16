import UIKit
import XCTest
import PlanBaseCore
@testable import PlanBase

@MainActor
final class MobileTextInputActivityTests: XCTestCase {
    func testInputNotificationImmediatelyPausesScheduledImportUntilResign() async throws {
        let fixture = try TextInputWindowFixture()
        let container = try PlanBaseContainerFactory.makeInMemory()
        var completions = 0
        let coordinator = CloudKitImportReconciliationCoordinator(
            context: container.mainContext, debounce: .milliseconds(20),
            onCompletion: { _ in completions += 1 }
        )
        let monitor = MobileTextInputActivity(
            applicationIsActive: { true }, currentTextInput: { fixture.currentInput }
        )
        defer { monitor.stop(); fixture.close() }
        monitor.onImportDeferralChange = { coordinator.setDefersProcessing($0) }
        monitor.start()
        coordinator.schedule(after: CloudKitSyncEventSummary(
            kind: .import, isCompleted: true, succeeded: true
        ))

        XCTAssertTrue(fixture.firstField.becomeFirstResponder())
        XCTAssertTrue(coordinator.isDeferringProcessing, "Pause must precede SwiftUI's next update.")
        try await Swift.Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(completions, 0)
        XCTAssertTrue(coordinator.isPending)

        XCTAssertTrue(fixture.firstField.resignFirstResponder())
        for _ in 0..<100 where completions == 0 {
            try await Swift.Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(completions, 1)
        XCTAssertFalse(coordinator.isPending)
    }

    func testBackgroundAndInactiveSceneKeepBothImportRequestsUntilReturn() async throws {
        let center = NotificationCenter()
        let lifecycle = TextInputLifecycleFixture()
        let monitor = MobileTextInputActivity(
            center: center, applicationIsActive: { lifecycle.isActive }, currentTextInput: { nil }
        )
        let container = try PlanBaseContainerFactory.makeInMemory()
        let activities = TaskActivityImportCoordinator(context: container.mainContext, debounce: .milliseconds(30))
        var completed = 0
        let imports = CloudKitImportReconciliationCoordinator(
            context: container.mainContext, debounce: .milliseconds(10), activityCoordinator: activities,
            onCompletion: { _ in completed += 1 }
        )
        monitor.onImportDeferralChange = {
            imports.setDefersProcessing($0)
            activities.setDefersProcessing($0)
        }
        monitor.start()
        defer { monitor.stop() }
        let event = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
        activities.schedule(after: event)
        imports.schedule(after: event)
        lifecycle.isActive = false
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertTrue(imports.isDeferringProcessing && activities.isDeferringProcessing)
        monitor.sceneIsActive = false
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        lifecycle.isActive = true
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        try await Swift.Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(imports.isPending && activities.isPending)
        XCTAssertEqual(completed, 0)
        XCTAssertNil(activities.lastReport)
        monitor.sceneIsActive = true
        for _ in 0..<100 where imports.isPending || activities.isPending {
            try await Swift.Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(completed, 1)
        XCTAssertNotNil(activities.lastReport)
    }

    func testRealTextFieldNotificationsBeginAndEndInput() async throws {
        let fixture = try TextInputWindowFixture()
        let monitor = MobileTextInputActivity(
            applicationIsActive: { true },
            currentTextInput: { fixture.currentInput }
        )
        defer { monitor.stop(); fixture.close() }
        monitor.start()

        XCTAssertTrue(fixture.firstField.becomeFirstResponder())
        XCTAssertTrue(monitor.isEditing)

        XCTAssertTrue(fixture.firstField.resignFirstResponder())
        try await settleFocus()
        XCTAssertFalse(monitor.isEditing)
    }

    func testHardwareKeyboardBeginAndEndDoNotRequireKeyboardNotifications() async throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        let monitor = makeMonitor(fixture, center: center)
        defer { monitor.stop(); fixture.close() }
        monitor.start()

        try begin(fixture.textView, center: center)
        XCTAssertTrue(monitor.isEditing)
        try end(fixture.textView, center: center)
        try await settleFocus()
        XCTAssertFalse(monitor.isEditing)
    }

    func testFocusTransitionAndLateEndOfFormerFieldKeepEditingTrue() async throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        let monitor = makeMonitor(fixture, center: center)
        defer { monitor.stop(); fixture.close() }
        monitor.start()
        try begin(fixture.firstField, center: center)

        try end(fixture.firstField, center: center)
        XCTAssertTrue(monitor.isEditing, "A focus handoff must not expose an immediate idle gap.")
        try await Swift.Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(monitor.isEditing)
        try begin(fixture.secondField, center: center)
        center.post(name: UITextField.textDidEndEditingNotification, object: fixture.firstField)
        try await settleFocus()
        XCTAssertTrue(monitor.isEditing)
        XCTAssertTrue(fixture.secondField.isFirstResponder)
    }

    func testKeyboardHideEndsActivityWhenNoInputRemains() async throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        let monitor = makeMonitor(fixture, center: center)
        defer { monitor.stop(); fixture.close() }
        monitor.start()

        // Keyboard notifications also cover a keyboard shown before begin arrives.
        center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        XCTAssertTrue(monitor.isEditing)
        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        try await settleFocus()
        XCTAssertFalse(monitor.isEditing)

        try begin(fixture.textView, center: center)
        XCTAssertTrue(fixture.textView.resignFirstResponder())
        // A dismissal without a delivered text-end notification must also settle.
        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        try await settleFocus()
        XCTAssertFalse(monitor.isEditing)
    }

    func testKeyboardHidePreservesAnActiveHardwareKeyboardResponder() async throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        let monitor = makeMonitor(fixture, center: center)
        defer { monitor.stop(); fixture.close() }
        monitor.start()
        try begin(fixture.firstField, center: center)

        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        try await settleFocus()
        XCTAssertTrue(fixture.firstField.isFirstResponder)
        XCTAssertTrue(monitor.isEditing)
    }

    func testBackgroundResetsAndForegroundRefreshFindsSurvivingResponder() throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        let lifecycle = TextInputLifecycleFixture()
        let monitor = MobileTextInputActivity(
            center: center,
            applicationIsActive: { lifecycle.isActive },
            currentTextInput: { fixture.currentInput }
        )
        defer { monitor.stop(); fixture.close() }
        monitor.start()
        try begin(fixture.firstField, center: center)
        XCTAssertTrue(monitor.isEditing)
        var paused: [Bool] = []
        monitor.onImportDeferralChange = { paused.append($0) }

        lifecycle.isActive = false
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertFalse(monitor.isEditing)
        center.post(name: UITextField.textDidBeginEditingNotification, object: fixture.firstField)
        center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        monitor.refresh()
        XCTAssertFalse(monitor.isEditing)

        XCTAssertTrue(fixture.firstField.isFirstResponder)
        lifecycle.isActive = true
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(monitor.isEditing)
        XCTAssertEqual(paused.first, true)
        XCTAssertFalse(paused.contains(false))
    }

    func testStartRefreshFindsExistingResponderAndStopRemovesObservers() async throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        let monitor = makeMonitor(fixture, center: center)
        defer { monitor.stop(); fixture.close() }

        XCTAssertTrue(fixture.firstField.becomeFirstResponder())
        monitor.start()
        monitor.start()
        XCTAssertTrue(monitor.isEditing)
        try end(fixture.firstField, center: center)
        monitor.stop()
        XCTAssertFalse(monitor.isEditing)

        try begin(fixture.textView, center: center)
        center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        monitor.refresh()
        try await settleFocus()
        XCTAssertFalse(monitor.isEditing)

        monitor.start()
        XCTAssertTrue(monitor.isEditing)
    }

    func testNotificationObserversDoNotRetainMonitor() throws {
        let fixture = try TextInputWindowFixture()
        let center = NotificationCenter()
        defer { fixture.close() }
        var monitor: MobileTextInputActivity? = makeMonitor(fixture, center: center)
        weak var releasedMonitor: MobileTextInputActivity?
        releasedMonitor = monitor
        monitor?.start()
        monitor = nil
        XCTAssertNil(releasedMonitor)
        center.post(name: UIResponder.keyboardWillShowNotification, object: nil)
    }

    private func makeMonitor(
        _ fixture: TextInputWindowFixture,
        center: NotificationCenter
    ) -> MobileTextInputActivity {
        MobileTextInputActivity(
            center: center,
            applicationIsActive: { true },
            currentTextInput: { fixture.currentInput }
        )
    }

    private func begin(_ input: UIView, center: NotificationCenter) throws {
        XCTAssertTrue(input.becomeFirstResponder())
        XCTAssertTrue(input.isFirstResponder)
        center.post(name: input is UITextView
            ? UITextView.textDidBeginEditingNotification
            : UITextField.textDidBeginEditingNotification, object: input)
    }

    private func end(_ input: UIView, center: NotificationCenter) throws {
        XCTAssertTrue(input.resignFirstResponder())
        center.post(name: input is UITextView
            ? UITextView.textDidEndEditingNotification
            : UITextField.textDidEndEditingNotification, object: input)
    }

    private func settleFocus() async throws {
        try await Swift.Task.sleep(for: .milliseconds(180))
    }
}

@MainActor
private final class TextInputLifecycleFixture {
    var isActive = true
}

@MainActor
private final class TextInputWindowFixture {
    let window: UIWindow
    let firstField = UITextField(frame: CGRect(x: 20, y: 80, width: 240, height: 44))
    let secondField = UITextField(frame: CGRect(x: 20, y: 140, width: 240, height: 44))
    let textView = UITextView(frame: CGRect(x: 20, y: 200, width: 240, height: 100))
    private weak var previousKeyWindow: UIWindow?

    init() throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else {
            throw XCTSkip("A foreground hosted iOS scene is required for first-responder checks.")
        }
        previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        window.rootViewController = controller
        for input in [firstField, secondField, textView] as [UIView] {
            controller.view.addSubview(input)
        }
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
    }

    var currentInput: UIView? {
        ([firstField, secondField, textView] as [UIView]).first(where: \.isFirstResponder)
    }

    func close() {
        window.endEditing(true)
        window.isHidden = true
        previousKeyWindow?.makeKey()
    }
}
