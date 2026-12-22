import SwiftUI

@available(watchOS 11, *)
public struct TemplateScopePicker: View {
    @Binding var scope: TemplateListScope
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(scope: Binding<TemplateListScope>) {
        _scope = scope
    }

    public var body: some View {
        Picker("작업 묶음 보기", selection: $scope) {
            ForEach(TemplateListScope.allCases) { scope in
                Text(scope.title).tag(scope)
            }
        }
#if os(watchOS)
        .pickerStyle(.navigationLink)
#else
        .planBaseAdaptiveSegmentedPicker()
        .labelsHidden()
        .accessibilityLabel("작업 묶음 보기")
        .frame(minHeight: PlanBaseControlMetrics.minimumTargetSize)
#endif
        .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 220)
    }
}
