import SwiftData
import SwiftUI

@available(watchOS 11, *)
public extension View {
    /// Attach only after a persistent container has opened. A failure must
    /// never prevent the rest of the board from becoming usable.
    func retiringLegacyFocus() -> some View {
        modifier(LegacyFocusRetirementModifier())
    }
}

@available(watchOS 11, *)
private struct LegacyFocusRetirementModifier: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .task {
                retire()
                await LegacyFocusNotifications.clear()
            }
            .onChange(of: phase) { _, value in
                if value == .active { retire() }
            }
            .alert("이전 집중 기록을 저장하지 못했어요", isPresented: $failed) {
                Button("다시 시도") { retire() }
                Button("나중에", role: .cancel) {}
            } message: {
                Text("이 기기에 원본이 남아 있어요. 다른 작업은 계속할 수 있습니다.")
            }
    }

    private func retire() {
        do {
            try FocusSessionService.retireLegacy(in: context)
            failed = false
        } catch FocusActiveSessionStoreError.appGroupContainerUnavailable {
            // An unsigned local build has no App Group and hence no legacy file.
        } catch {
            failed = true
        }
    }
}
