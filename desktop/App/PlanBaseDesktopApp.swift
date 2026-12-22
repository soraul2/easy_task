import AppKit
import SwiftData
import SwiftUI
import PlanBaseCore

#if DEBUG
enum PlanBaseDesktopLaunchEnvironment {
    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
    }

    static var usesEventHistoryFixtures: Bool {
        ProcessInfo.processInfo.arguments.contains(
            "--ui-testing-event-history-fixtures"
        )
    }
}
#endif

@main
@MainActor
struct PlanBaseDesktopApp: App {
    @State private var startup = PlanBaseStartupSession()

    var body: some Scene {
        WindowGroup {
            Group {
                switch startup.state {
                case .opening:
                    PlanBaseLoadingView()
                        .accessibilityIdentifier("planbase-startup-loading")
                case .ready(_, let context):
                    Group {
#if DEBUG
                        if Self.isCloudKitProbeRequested {
                            Color.clear
                        } else {
                            AppRootView(
                                hasCompletedBootstrap: true,
                                bootstrapImageMigrationReport: startup.legacyImageMigrationReport,
                                takePendingBootstrapImport: startup.takePendingImport,
                                startupOpenURLRevision: startup.pendingOpenURLRevision,
                                takePendingStartupOpenURLs: startup.takePendingOpenURLs
                            )
                        }
#else
                        AppRootView(
                            hasCompletedBootstrap: true,
                            bootstrapImageMigrationReport: startup.legacyImageMigrationReport,
                            takePendingBootstrapImport: startup.takePendingImport,
                            startupOpenURLRevision: startup.pendingOpenURLRevision,
                            takePendingStartupOpenURLs: startup.takePendingOpenURLs
                        )
#endif
                    }
                    .planBaseStartupContext(context)
                case .failed(let details):
                    PlanBaseRecoveryView(details: details) {
                        startup.retry()
                    }
                }
            }
            .frame(minWidth: 900, minHeight: 680)
            .environment(\.locale, Locale(identifier: "ko_KR"))
            .onOpenURL(perform: startup.recordOpenURL)
            .task(id: startup.attempt) {
                await startup.load(open: Self.openPersistentStore,
                                   performIntegrity: Self.shouldPrepareIntegrity,
                                   legacyImageMigration: PlanBaseLegacyImageMigrationConfiguration(
                                       appSupportFolder: PlanBaseCompatibility.legacyDesktopImageFolderName
                                   ),
                                   onReady: Self.completeStartup)
            }
        }
    }

    private static func openPersistentStore() async throws -> ModelContainer {
#if DEBUG
        if PlanBaseDesktopLaunchEnvironment.isUITesting {
            let container: ModelContainer
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-performance") {
                let directory = URL.applicationSupportDirectory
                    .appendingPathComponent("PlanBaseResponsivenessFixtures", isDirectory: true)
                    .appendingPathComponent(
                        Bundle.main.bundleIdentifier ?? "com.soraul2.planbase.responsiveness-diagnostic",
                        isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                container = try await PlanBaseContainerFactory.makeAppPersistentAsync(
                    storeURL: directory.appendingPathComponent("v1.store"), mode: .local)
                try ResponsivenessPreviewFixtures.seed(in: container.mainContext)
            } else {
                container = try MemoUITestSupport.makeContainer(arguments: ProcessInfo.processInfo.arguments)
                try DiscoveryPreviewFixtures.seed(in: container.mainContext)
            }
            return container
        }
        _ = try PlanBaseContainerFactory.initializeDevelopmentCloudKitSchemaIfRequested()
#endif
        return try await PlanBaseContainerFactory.makeAppPersistentAsync()
    }

    private static var shouldPrepareIntegrity: Bool {
#if DEBUG
        // Explicit convergence probes own their fixture setup and reconciliation.
        !isCloudKitProbeRequested
#else
        true
#endif
    }

    private static func completeStartup(container: ModelContainer, context: ModelContext) {
#if DEBUG
        startCloudKitProbeIfRequested(context: context)
#endif
    }

#if DEBUG
    private static var isCloudKitProbeRequested: Bool {
        CloudKitConvergenceProbe.isProbeInvocation(
            arguments: ProcessInfo.processInfo.arguments
        )
    }

    private static func startCloudKitProbeIfRequested(context: ModelContext) {
        guard isCloudKitProbeRequested else { return }

        Swift.Task { @MainActor in
            _ = await CloudKitConvergenceProbe.runIfRequested(
                context: context
            )
        }
    }
#endif
}
