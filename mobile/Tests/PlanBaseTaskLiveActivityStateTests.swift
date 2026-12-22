import AppIntents
import XCTest
@testable import PlanBase

final class PlanBaseTaskLiveActivityStateTests: XCTestCase {
    func testBrowsingTasksIsAllowedWhileLockedAndStateChangesRequireUnlocking() {
        XCTAssertEqual(AdvancePlanBaseTaskIntent.authenticationPolicy, .alwaysAllowed)
        XCTAssertEqual(StartPlanBaseTaskIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(CompletePlanBaseTaskIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(PausePlanBaseFocusIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(ResumePlanBaseFocusIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(StopPlanBaseFocusIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
    }

    func testLegacyPayloadStillDecodesAsDoingWithOriginalTimerWireKey() throws {
        let id = UUID()
        let data = try JSONSerialization.data(withJSONObject: [
            "taskSessionID": "legacy", "taskID": id.uuidString,
            "title": "이전 진행 작업", "completedCount": 1, "totalCount": 3,
            "hasNextTask": true, "requiresCompletionConfirmation": false,
            "updatedAt": 12345.0
        ])
        let state = try JSONDecoder().decode(PlanBaseTaskActivityAttributes.ContentState.self, from: data)
        XCTAssertFalse(state.isTodo)
        XCTAssertFalse(state.isFocusSession)
        XCTAssertEqual(state.elapsedTimerStartedAt, Date(timeIntervalSinceReferenceDate: 12345))
        XCTAssertEqual(state.taskID, id)
    }

    func testTodoPayloadRoundTripsAndKeepsUpdatedAtWireCompatibility() throws {
        let state = PlanBaseTaskActivityAttributes.ContentState(
            taskSessionID: "selection:revision", taskID: UUID(), title: "할 일",
            completedCount: 2, totalCount: 3, hasNextTask: false,
            requiresCompletionConfirmation: false,
            elapsedTimerStartedAt: Date(timeIntervalSinceReferenceDate: 54321), taskStatusRawValue: "todo")
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PlanBaseTaskActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(decoded, state)
        XCTAssertTrue(decoded.isTodo)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(json["updatedAt"])
        XCTAssertNil(json["elapsedTimerStartedAt"])
    }

    func testFocusHasPriorityOverOrdinaryTaskStatus() {
        let state = PlanBaseTaskActivityAttributes.ContentState(
            taskSessionID: "focus", taskID: UUID(), title: "집중", completedCount: 0, totalCount: 0,
            hasNextTask: false, requiresCompletionConfirmation: false, elapsedTimerStartedAt: Date(),
            taskStatusRawValue: "todo", focusSessionID: UUID(), focusRevision: 1)
        XCTAssertTrue(state.isFocusSession)
        XCTAssertFalse(state.isTodo)
    }

    func testLegacyAttributesDecodeWithoutCreationDate() throws {
        let data = try JSONSerialization.data(withJSONObject: ["activityID": UUID().uuidString, "dayKey": "2026-09-17"])
        let attributes = try JSONDecoder().decode(PlanBaseTaskActivityAttributes.self, from: data)
        XCTAssertNil(attributes.createdAt)
        XCTAssertEqual(attributes.dayKey, "2026-09-17")
    }
    private func timerState(focus: Bool = false, overrides: [String: Any] = [:]) throws -> PlanBaseTaskActivityAttributes.ContentState {
        var json: [String: Any] = [
            "taskSessionID": "task-session", "taskID": "00000000-0000-4000-8000-000000000001",
            "title": "테스트", "completedCount": 0, "totalCount": 2,
            "hasNextTask": true, "requiresCompletionConfirmation": false, "updatedAt": 1000.0,
            "taskStatusRawValue": "doing"
        ]
        if focus {
            json.merge([
                "focusSessionID": "00000000-0000-4000-8000-000000000002", "focusRevision": 1,
                "focusPhaseRawValue": "focus", "focusRunStateRawValue": "running", "focusDeadline": 1300.0
            ]) { _, new in new }
        }
        json.merge(overrides) { _, new in new }
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try decoder.decode(PlanBaseTaskActivityAttributes.ContentState.self,
                                  from: JSONSerialization.data(withJSONObject: json))
    }

    func testOrdinaryTimerUsesUnboundedStartIncludingLongAccumulatedTime() throws {
        for start in [1000.0, -3600, -36000, -360000] {
            let state = try timerState(overrides: ["updatedAt": start])
            XCTAssertEqual(state.timerPresentation, .elapsed(startedAt: Date(timeIntervalSinceReferenceDate: start)))
        }
        XCTAssertEqual(try timerState(overrides: ["taskStatusRawValue": "todo"]).timerPresentation, .todo)
        XCTAssertEqual(try timerState(overrides: ["taskStatusRawValue": NSNull()]).timerPresentation,
                       .elapsed(startedAt: Date(timeIntervalSinceReferenceDate: 1000)))
    }

    func testLegacyFocusAndBreakPayloadsCanOnlyBeRetired() throws {
        for phase in ["focus", "breakTime"] {
            for state in ["running", "paused"] {
                let previous = try timerState(focus: true, overrides: [
                    "focusPhaseRawValue": phase, "focusRunStateRawValue": state, "taskStatusRawValue": "todo"
                ])
                XCTAssertEqual(previous.timerPresentation, .retired)
                XCTAssertFalse(previous.isTodo)
            }
        }
        XCTAssertEqual(try timerState(overrides: ["focusDeadline": 1300.0]).timerPresentation, .retired)
    }

    func testTimerIdentityIgnoresNonTimerUpdatesButTracksTaskAndRevision() throws {
        let ordinary = try timerState()
        XCTAssertEqual(ordinary.timerIdentity, try timerState(overrides: ["title": "다른 제목", "completedCount": 1, "themeID": "other"]).timerIdentity)
        XCTAssertNotEqual(ordinary.timerIdentity, try timerState(overrides: ["taskSessionID": "next-selection"]).timerIdentity)
        XCTAssertNotEqual(ordinary.timerIdentity, try timerState(overrides: ["taskID": UUID().uuidString]).timerIdentity)
        XCTAssertNotEqual(ordinary.timerIdentity, try timerState(overrides: ["updatedAt": 900.0]).timerIdentity)
        XCTAssertNotEqual(try timerState(focus: true).timerIdentity,
                          try timerState(focus: true, overrides: ["focusRevision": 2]).timerIdentity)
    }

    func testNonfiniteTimesAreInvalid() throws {
        for value in ["Infinity", "-Infinity", "NaN"] {
            XCTAssertEqual(try timerState(overrides: ["updatedAt": value]).timerPresentation, .invalid(.invalidStart))
            XCTAssertEqual(try timerState(focus: true, overrides: ["focusDeadline": value]).timerPresentation, .retired)
        }
    }

    func testPresentationDoesNotAddWireKeys() throws {
        let state = try timerState(focus: true)
        _ = state.timerPresentation
        _ = state.timerIdentity
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        XCTAssertNil(json["timerPresentation"])
        XCTAssertNil(json["timerIdentity"])
        XCTAssertNil(json["elapsedTimerStartedAt"])
        XCTAssertEqual(json["updatedAt"] as? Double, 1000)
    }

}
