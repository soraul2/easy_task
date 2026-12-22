#if os(iOS) || os(macOS)
import SwiftUI

@available(watchOS 11, *)
public struct SavedTaskQuickEntrySuggestions: View {
    public let controller: SavedTaskQuickEntryController
    private let selectedDate: Date
    private let onAdd: (UUID) -> Void
    private let onManage: () -> Void
    private let onManageRoutines: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(controller: SavedTaskQuickEntryController, selectedDate: Date, onAdd: @escaping (UUID) -> Void,
                onManage: @escaping () -> Void, onManageRoutines: @escaping () -> Void) {
        self.controller = controller
        self.selectedDate = selectedDate
        self.onAdd = onAdd
        self.onManage = onManage
        self.onManageRoutines = onManageRoutines
    }

    public var body: some View {
        if controller.isPresented {
            let suggestions = controller.suggestions
            let duplicateAliases = duplicatedAliases(in: controller.entries)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    targetDate
                        .accessibilityIdentifier("quick-entry-target-date")
                    Spacer(minLength: 0)
                    manageButton
                }
                if let failure = controller.failure {
                    Label(failure, systemImage: "exclamationmark.circle")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("quick-entry-error")
                }
                if suggestions.isEmpty {
                    Text(controller.entries.isEmpty ? "입력어 관리에서 작업을 저장하거나 작업 묶음에 입력어를 설정해 주세요." : "일치하는 항목이 없어요. 입력어 또는 이름을 확인해 주세요.")
                        .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("quick-entry-empty")
                } else {
                    #if os(macOS)
                    ScrollViewReader { proxy in
                        ScrollView {
                            suggestionRows(suggestions, duplicateAliases: duplicateAliases)
                        }
                        .frame(maxHeight: dynamicTypeSize.isAccessibilitySize ? 320 : 220)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("quick-entry-results")
                        .onChange(of: controller.highlightedID) { _, id in
                            if let id { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                    #else
                    // The board already scrolls. A second scroll region can trap touch gestures
                    // when large text places the candidate below the keyboard or tab bar.
                    suggestionRows(suggestions, duplicateAliases: duplicateAliases)
                    #endif
                }
                Text(footer)
                    .font(.caption).foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .foregroundStyle(AppTheme.primaryText)
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(AppTheme.border, lineWidth: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("quick-entry-suggestions")
        } else if controller.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("/로 저장한 작업과 작업 묶음을 찾아보세요.")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
        }
    }

    // Keep the date and the first result above the keyboard on short screens.
    @ViewBuilder private var targetDate: some View {
        if dynamicTypeSize >= .xxLarge {
            Text(DayKey.display(selectedDate))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityLabel("\(DayKey.display(selectedDate))요일에 추가")
        } else {
            LibraryTargetDateLabel(selectedDate: selectedDate)
        }
    }

    private var manageButton: some View {
        Menu {
            Button("저장한 작업", systemImage: "bookmark", action: onManage)
            Button("작업 묶음", systemImage: "square.grid.3x3", action: onManageRoutines)
        } label: {
            if dynamicTypeSize >= .xxLarge {
                Image(systemName: "gearshape")
                    .font(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            } else {
                Label("입력어 관리", systemImage: "chevron.down")
                    .fixedSize()
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain).foregroundStyle(AppTheme.accent)
        .accessibilityLabel("입력어 관리")
        .accessibilityIdentifier("quick-entry-manage")
    }

    private func suggestionRows(_ entries: [SavedTaskEntry], duplicateAliases: Set<String>) -> some View {
        LazyVStack(spacing: 6) {
            ForEach(entries) { entry in row(entry, duplicateAliases: duplicateAliases).id(entry.id) }
        }
    }

    private func duplicatedAliases(in entries: [SavedTaskEntry]) -> Set<String> {
        // Compute once per view update instead of scanning the entire library
        // for every row. It stays fresh after edits/imports without a retained cache.
        var seen = Set<String>()
        var duplicates = Set<String>()
        for entry in entries {
            guard let alias = SavedTaskShortcutRules.aliasKey(entry.quickEntryAlias) else { continue }
            if !seen.insert(alias).inserted { duplicates.insert(alias) }
        }
        return duplicates
    }

    private var footer: String {
        #if os(macOS)
        "↑↓ 선택 · ↵ 추가 · ⎋ 닫기"
        #else
        "항목을 누르거나 입력어를 끝까지 입력한 뒤 추가하세요."
        #endif
    }

    private func row(_ entry: SavedTaskEntry, duplicateAliases: Set<String>) -> some View {
        let selected = controller.highlightedID == entry.id
        let alias = SavedTaskShortcutRules.aliasKey(entry.quickEntryAlias)
        let duplicate = alias.map { duplicateAliases.contains($0) } ?? false
        return Button { onAdd(entry.id) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.draft.title).font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let alias {
                        Text("/\(alias)\(duplicate ? " · 입력어 중복" : "")")
                            .font(.caption.monospaced()).foregroundStyle(AppTheme.accent)
                    }
                    let details = [entry.routineItemCount.map { "작업 묶음 · 작업 \($0)개" },
                                   entry.categoryPath, entry.draft.estimatedMinutes.map { "예상 \($0)분" },
                                   entry.draft.checklistTitles.isEmpty ? nil : "체크리스트 \(entry.draft.checklistTitles.count)개"]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !details.isEmpty { Text(details).font(.caption).foregroundStyle(AppTheme.secondaryText) }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "return" : entry.routineItemCount == nil ? "plus" : "square.grid.3x3")
                    .foregroundStyle(AppTheme.accent).accessibilityHidden(true)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(selected ? AppTheme.selectedTab : AppTheme.input, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.draft.title)\(alias.map { " /\($0)" } ?? "") 추가")
        .accessibilityValue(entry.routineItemCount.map { "작업 묶음, 작업 \($0)개, \(entry.categoryLabel)" } ?? entry.categoryLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("quick-entry-result-\(entry.id)")
    }
}
#endif
