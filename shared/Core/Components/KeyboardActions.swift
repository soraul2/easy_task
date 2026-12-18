#if os(iOS)
import SwiftUI

public extension View {
    /// SwiftUI's keyboard toolbar can build an invalid fixed frame while
    /// attaching its input accessory. Keep the input view mounted and let
    /// the safe area reserve the measured height of the actions instead.
    func planBaseKeyboardActions<Actions: View>(
        isPresented: Bool,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isPresented {
                HStack(spacing: 16, content: actions)
                    .buttonStyle(KeyboardActionStyle())
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 16)
                    .background(.regularMaterial)
                    .overlay(alignment: .top) { Divider() }
            }
        }
    }
}

private struct KeyboardActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.tint)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: PlanBaseControlMetrics.minimumTargetSize,
                   minHeight: PlanBaseControlMetrics.minimumTargetSize)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}
#endif
