import SwiftUI

@available(watchOS 11, *)
public struct TemplateSearchField: View {
    @Binding var text: String

    public init(text: Binding<String>) {
        _text = text
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(AppTheme.secondaryText)

            TextField("이름·입력어·작업·분류 검색", text: $text,
                      prompt: Text("이름·입력어·작업·분류 검색").foregroundStyle(AppTheme.secondaryText))
                .textFieldStyle(.plain)
                .foregroundStyle(AppTheme.primaryText)
                .accessibilityIdentifier("template-search")

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(minWidth: PlanBaseControlMetrics.minimumTargetSize,
                               minHeight: PlanBaseControlMetrics.minimumTargetSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(AppTheme.secondaryText)
                .help("검색어 지우기")
                .accessibilityLabel("작업 묶음 검색어 지우기")
            }
        }
        .padding(10)
        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border, lineWidth: 1)
        }
    }
}
