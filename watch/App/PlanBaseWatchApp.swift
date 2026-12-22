#if os(watchOS)
import PlanBaseCore
import SwiftData
import SwiftUI
import UserNotifications
import WatchKit

@main
struct PlanBaseWatchApp: App {
    @WKApplicationDelegateAdaptor(PlanBaseWatchApplicationDelegate.self)
    private var applicationDelegate

    var body: some Scene {
        WindowGroup {
            Group {
                if #available(watchOS 11, *) {
                    if usesCompatibilityMode {
                        WatchCompanionView()
                    } else {
                        PlanBaseModernWatchRoot()
                            .task {
                                // Deliver an existing watchOS 10 outbox after an OS upgrade.
                                let companion = WatchCompanionController.shared.state
                                if !companion.pending.isEmpty || companion.activeFocus != nil || companion.completedFocus != nil {
                                    WatchCompanionController.shared.start()
                                }
                            }
                    }
                } else {
                    WatchCompanionView()
                }
            }
            .environment(\.locale, Locale(identifier: "ko_KR"))
        }
    }

    private var usesCompatibilityMode: Bool {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--watch-companion-mode") { return true }
#endif
        return false
    }
}

@available(watchOS 11, *)
private struct PlanBaseModernWatchRoot: View {
    @State private var persistenceState: WatchPersistenceState?

    var body: some View {
        Group {
            Group {
                switch persistenceState {
                case .some(.ready(let modelContainer)):
                    WatchRootView()
                        .modelContainer(modelContainer)
                case .some(.failed(let details)):
                    WatchPersistenceRecoveryView(details: details) {
                        persistenceState = Self.makePersistenceState()
                    }
                case nil:
                    ProgressView("준비 중")
                }
            }
            .environment(\.locale, Locale(identifier: "ko_KR"))
#if DEBUG
            .transformEnvironment(\.dynamicTypeSize) { size in
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--ui-testing"),
                   arguments.contains("--ui-testing-accessibility-text-size") {
                    size = .xxxLarge
                }
            }
#endif
        }
        .task {
            guard persistenceState == nil else { return }
            persistenceState = Self.makePersistenceState()
        }
    }

    @MainActor
    private static func makePersistenceState() -> WatchPersistenceState {
        do {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
                let container = try PlanBaseContainerFactory.makeInMemory()
                if !ProcessInfo.processInfo.arguments.contains("--ui-testing-empty-board") {
                    SeedService.seedIfNeeded(context: container.mainContext,
                        tasks: [], events: [], templates: [], reviews: [], policy: .demo)
                }
                return .ready(container)
            }
#endif
            return .ready(try PlanBaseContainerFactory.makeAppPersistent())
        } catch {
            print("PlanBase Watch 저장소를 열 수 없습니다: \(CloudKitErrorDescription.diagnosticCode(for: error))")
            return .failed(error.localizedDescription)
        }
    }
}

final class PlanBaseWatchApplicationDelegate: NSObject, WKApplicationDelegate,
    UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(LegacyFocusNotifications.owns(notification.request.identifier) ? [] : [.banner, .sound])
    }
}

@available(watchOS 11, *)
private enum WatchPersistenceState {
    case ready(ModelContainer)
    case failed(String)
}

@available(watchOS 11, *)
private struct WatchPersistenceRecoveryView: View {
    let details: String
    let retry: () -> Void

    var body: some View {
        PlanBaseRecoveryView(details: details, retry: retry)
    }
}
#endif
