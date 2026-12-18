import SwiftData
import SwiftUI

@available(watchOS 11, *)
private struct PlanBaseContentIsActiveKey: EnvironmentKey {
    static let defaultValue = true
}

@available(watchOS 11, *)
private struct PlanBaseDefersDataRefreshKey: EnvironmentKey {
    static let defaultValue = false
}

@available(watchOS 11, *)
public extension EnvironmentValues {
    var planBaseContentIsActive: Bool {
        get { self[PlanBaseContentIsActiveKey.self] }
        set { self[PlanBaseContentIsActiveKey.self] = newValue }
    }

    /// Keeps incoming revisions pending while an input session owns the UI.
    /// This does not suspend persistence or CloudKit transport.
    var planBaseDefersDataRefresh: Bool {
        get { self[PlanBaseDefersDataRefreshKey.self] }
        set { self[PlanBaseDefersDataRefreshKey.self] = newValue }
    }
}

@available(watchOS 11, *)
public extension View {
    /// Place the explicit screen context inside SwiftData's container
    /// modifier. The reverse order silently replaces it with mainContext
    /// and disconnects screen observers from commands issued at startup.
    func planBaseStartupContext(_ context: ModelContext) -> some View {
        environment(\.modelContext, context)
            .modelContainer(context.container)
    }

    /// Retains the view and its editor/scroll state; only data refresh is deferred.
    func refreshVisibleData(
        key: String,
        domains: PersistenceChangeDomains,
        refresh: @escaping @MainActor () throws -> Void
    ) -> some View {
        modifier(VisibleDataRefresh(key: key, domains: domains, refresh: refresh))
    }
}

@available(watchOS 11, *)
private struct VisibleDataRefresh: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.planBaseContentIsActive) private var isActive
    @Environment(\.planBaseDefersDataRefresh) private var defersRefresh
    @State private var revision: PersistenceViewRevision?
    @State private var lastRequest: Request?
    @State private var refreshError: String?
    @State private var foregroundRevision = 0
    let key: String
    let domains: PersistenceChangeDomains
    let refresh: @MainActor () throws -> Void

    private struct Request: Equatable {
        let key: String
        let revision: Int
        let foreground: Int
    }

    func body(content: Content) -> some View {
        // Do not observe revisions from hidden content. Its observer still records
        // changes, and the latest token is read when it becomes visible again.
        // Initial content and explicit navigation (for example a new board day)
        // still load. Only refreshes of the current content wait for editing.
        let canRefresh = !defersRefresh || lastRequest?.key != key
        let request: Request? = isActive && canRefresh && scenePhase == .active && revision != nil
            ? Request(key: key, revision: revision!.value, foreground: foregroundRevision) : nil
        content
            .onAppear {
                if revision == nil { revision = PersistenceViewRevision(context: context, domains: domains) }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { foregroundRevision &+= 1 }
            }
            .task(id: request) {
                guard let request, request != lastRequest else { return }
                await Swift.Task.yield()
                guard !Swift.Task.isCancelled else { return }
                do {
                    try refresh()
                    lastRequest = request
                } catch {
                    refreshError = error.localizedDescription
                }
            }
            .alert("내용을 불러오지 못했습니다", isPresented: Binding(
                get: { refreshError != nil }, set: { if !$0 { refreshError = nil } }
            )) {
                Button("다시 시도") { refreshError = nil; foregroundRevision &+= 1 }
                Button("닫기", role: .cancel) {}
            } message: { Text(refreshError ?? "") }
    }
}
