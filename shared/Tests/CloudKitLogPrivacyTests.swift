import CloudKit
import CoreData
import Foundation
import Testing
@testable import EasyTaskCore

struct CloudKitLogPrivacyTests {
    private static let marker = "PB_PRIVATE_CANARY_061927"
    private static let identifier = "A55F234C-1BAC-4DE3-BBA1-ABCCC46BD74E"

    private func nestedError() -> NSError {
        let details = [
            NSLocalizedDescriptionKey: "\(Self.marker) description",
            NSLocalizedFailureReasonErrorKey: "file:///private/\(Self.marker)/\(Self.identifier)",
            NSLocalizedRecoverySuggestionErrorKey: "\(Self.marker)@example.invalid",
            NSFilePathErrorKey: "/path/\(Self.marker)"
        ]
        let quota = NSError(domain: CKErrorDomain, code: CKError.Code.quotaExceeded.rawValue, userInfo: details)
        let network = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: details)
        let wrapper = NSError(domain: Self.marker, code: 77, userInfo: [
            NSDetailedErrorsKey: [network, network],
            NSLocalizedFailureReasonErrorKey: Self.identifier
        ])
        return NSError(domain: CKErrorDomain, code: CKError.Code.partialFailure.rawValue, userInfo: [
            NSUnderlyingErrorKey: wrapper,
            CKPartialErrorsByItemIDKey: [Self.marker: quota],
            NSLocalizedRecoverySuggestionErrorKey: Self.marker
        ])
    }

    @Test func nestedDiagnosticContainsOnlyKnownTypesAndCodes() {
        let error = nestedError()
        let value = CloudKitErrorDescription.diagnosticDescription(for: error)
        #expect(!value.contains(Self.marker))
        #expect(!value.contains(Self.identifier))
        #expect(!value.contains("/"))
        #expect(!value.contains("recovery="))
        #expect(!value.contains("reason="))
        #expect(value.contains("CKErrorDomain(\(CKError.Code.partialFailure.rawValue))"))
        #expect(value.contains("CKErrorDomain(\(CKError.Code.quotaExceeded.rawValue))"))
        #expect(value.contains("NSURLErrorDomain(\(NSURLErrorTimedOut))"))
        #expect(value.components(separatedBy: " <- ").count == 4)
        #expect(value.contains("Other(77)"))
        #expect(CloudKitErrorDescription.userFacingDescription(for: error) == CloudKitErrorDescription.quotaExceeded)
    }

    @Test func logNestedFailureThroughProductionLogger() {
        CloudKitSyncService.logFailure(kind: .import, error: nestedError())
    }

    @Test func probeResultExposesOnlyTheScriptStatus() throws {
        let result = CloudKitProbeRunResult(
            role: .reader, token: try #require(UUID(uuidString: Self.identifier)), passed: false,
            error: Self.marker
        )
        #expect(CloudKitConvergenceProbe.publicResult(result) == #"{"kind":"event","passed":false,"role":"reader"}"#)
        CloudKitConvergenceProbe.emit(result)
    }

    @Test func largeBatchCapsLogsWithoutLosingRecoveryAdvice() {
        var errors = [nestedError()]
        errors += (0..<500).map { NSError(domain: NSCocoaErrorDomain, code: $0) }
        let error = NSError(domain: NSCocoaErrorDomain, code: 1_001, userInfo: [NSDetailedErrorsKey: errors])
        let value = CloudKitErrorDescription.diagnosticDescription(for: error)
        #expect(value.hasSuffix("…"))
        #expect(value.count < 400)
        #expect(CloudKitErrorDescription.userFacingDescription(for: error) == CloudKitErrorDescription.quotaExceeded)
    }
}
