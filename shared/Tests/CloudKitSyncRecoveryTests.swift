import Foundation
import Testing
@testable import EasyTaskCore

@Suite("CloudKit sync error recovery")
@MainActor
struct CloudKitSyncRecoveryTests {
    @Test("a successful later export clears a failed export with another UUID")
    func newIdentifierRetryClearsPriorError() {
        let monitor = CloudKitSyncMonitor()
        monitor.record(.init(kind: .export, isCompleted: true, succeeded: false,
                             errorDescription: "네트워크 오류"))
        monitor.record(.init(kind: .export, isCompleted: true, succeeded: true))
        #expect(monitor.syncErrorDescription == nil)
        #expect(monitor.lastErrorDescription == nil)
    }

    @Test("export recovery keeps a failed import and an unrelated data issue")
    func recoveryDoesNotHideOtherOperations() {
        let monitor = CloudKitSyncMonitor()
        monitor.record(.init(kind: .import, isCompleted: true, succeeded: false,
                             errorDescription: "가져오기 실패"))
        monitor.record(.init(kind: .export, isCompleted: true, succeeded: false,
                             errorDescription: "내보내기 실패"))
        monitor.recordIssue("데이터 점검 필요")
        monitor.record(.init(kind: .export, isCompleted: true, succeeded: true))
        #expect(monitor.syncErrorDescription == "가져오기 실패")
        #expect(monitor.lastErrorDescription == "데이터 점검 필요")
    }

    @Test("an overlapping operation cannot resolve a sibling failure", arguments: [true, false])
    func concurrentFailureSurvivesSuccess(withDates: Bool) {
        let monitor = CloudKitSyncMonitor()
        let runningID = UUID()
        monitor.record(.init(identifier: runningID, kind: .export,
                             startedAt: withDates ? date(10) : nil,
                             isCompleted: false, succeeded: false))
        monitor.record(.init(kind: .export,
                             startedAt: withDates ? date(5) : nil,
                             completedAt: withDates ? date(20) : nil,
                             isCompleted: true, succeeded: false,
                             errorDescription: "병렬 내보내기 실패"))
        monitor.record(.init(identifier: runningID, kind: .export,
                             startedAt: withDates ? date(10) : nil,
                             completedAt: withDates ? date(30) : nil,
                             isCompleted: true, succeeded: true))
        #expect(!monitor.isSyncing)
        #expect(monitor.syncErrorDescription == "병렬 내보내기 실패")
    }

    @Test("a delayed old failure cannot restore an error resolved by a newer retry")
    func lateCompletionUsesEventTimes() {
        let monitor = CloudKitSyncMonitor()
        monitor.record(.init(kind: .export, startedAt: date(30), completedAt: date(40),
                             isCompleted: true, succeeded: true))
        monitor.record(.init(kind: .export, startedAt: date(10), completedAt: date(20),
                             isCompleted: true, succeeded: false,
                             errorDescription: "늦게 전달된 이전 오류"))
        #expect(monitor.syncErrorDescription == nil)
        monitor.record(.init(kind: .export, startedAt: date(35), completedAt: date(45),
                             isCompleted: true, succeeded: false,
                             errorDescription: "새 병렬 작업 오류"))
        #expect(monitor.syncErrorDescription == "새 병렬 작업 오류")
    }

    @Test("unknown operation success resolves only its own identifier")
    func unknownOperationsStayIndependent() {
        let monitor = CloudKitSyncMonitor()
        let failedID = UUID()
        monitor.record(.init(identifier: failedID, kind: .unknown,
                             isCompleted: true, succeeded: false,
                             errorDescription: "알 수 없는 작업 오류"))
        monitor.record(.init(kind: .unknown, isCompleted: true, succeeded: true))
        #expect(monitor.syncErrorDescription == "알 수 없는 작업 오류")
        monitor.record(.init(identifier: failedID, kind: .unknown,
                             isCompleted: true, succeeded: true))
        #expect(monitor.syncErrorDescription == nil)
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }
}
