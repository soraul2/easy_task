#if os(iOS) || os(macOS)
import SwiftUI

struct LibraryCategoryFilters: View {
    typealias Filter = SavedTaskCategoryFilter
    @Environment(\.dynamicTypeSize) private var typeSize
    let categories: [SavedTaskCategoryInfo]
    let sidebar: Bool
    @Binding var selection: Filter
    @Binding var favoritesOnly: Bool
    var identifierPrefix: String = "saved"
    let onManage: () -> Void

    private var parents: [SavedTaskCategoryInfo] { categories.filter { $0.parentID == nil } }
    private var root: UUID? {
        guard case let .category(id) = selection else { return nil }
        return categories.first { $0.id == id }?.parentID ?? id
    }

    private var children: [SavedTaskCategoryInfo] {
        guard let root else { return [] }
        return categories.filter { $0.parentID == root && !$0.needsReview }
    }

    var body: some View {
        let selectedParent = root
        if sidebar {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    favorites
                    Divider().padding(.vertical, 8)
                    Text("분야").font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText).padding(.leading, 10)
                    chip("전체", symbol: "square.grid.2x2", filter: .all)
                    ForEach(parents) { parent in
                        chip(parent.name, symbol: parent.systemImage, filter: .category(parent.id),
                             parent: selectedParent == parent.id)
                        if selectedParent == parent.id {
                            ForEach(children) { child in
                                chip(child.name, symbol: "arrow.turn.down.right", filter: .category(child.id))
                                    .padding(.leading, 14)
                            }
                        }
                    }
                    chip("미분류", symbol: "tray", filter: .unclassified)
                    Divider().padding(.vertical, 8)
                    Button(action: onManage) {
                        Label("분류 관리", systemImage: "folder")
                            .padding(.horizontal, 10).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain).foregroundStyle(AppTheme.secondaryText)
                }
                .padding(12)
            }
            .frame(width: 192)
            .background(AppTheme.input.opacity(0.36))
        } else if typeSize.isAccessibilitySize {
            HStack(alignment: .center, spacing: 12) {
                favorites
                Menu {
                    categoryOptions
                } label: {
                    HStack {
                        Text(selectedPath)
                            .font(.body.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel("전체 분류")
                .accessibilityValue(selectedPath)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    favorites
                    strip(showing: selectedParent.map(Filter.category) ?? selection) {
                        chip("전체", symbol: "square.grid.2x2", filter: .all)
                        ForEach(parents) { parent in
                            chip(parent.name, symbol: parent.systemImage, filter: .category(parent.id),
                                 parent: selectedParent == parent.id)
                        }
                        chip("미분류", symbol: "tray", filter: .unclassified)
                    }
                    Menu {
                        categoryOptions
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.title3).frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("전체 분류")
                }
                if !children.isEmpty, let parent = parents.first(where: { $0.id == selectedParent }) {
                    strip(showing: selection) {
                        chip("\(parent.name) 전체", symbol: nil, filter: .category(parent.id))
                        ForEach(children) { item in
                            chip(item.name, symbol: nil, filter: .category(item.id))
                        }
                    }
                }
            }
        }
    }

    private func strip<Content: View>(showing filter: Filter, @ViewBuilder content: () -> Content) -> some View {
        let row = HStack(spacing: 6, content: content)
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) { row }
                .onChange(of: filter, initial: true) { _, value in
                    reader.scrollTo(value, anchor: .center)
                }
        }
    }

    private var selectedPath: String {
        switch selection {
        case .all: "전체"
        case .unclassified: "미분류"
        case let .category(id): categories.first { $0.id == id }?.path ?? "분류 확인 중"
        }
    }

    @ViewBuilder private var categoryOptions: some View {
        Button("전체") { selection = .all }
        Button("미분류") { selection = .unclassified }
        Divider()
        ForEach(categories.filter { !$0.needsReview }) { item in
            Button(item.path) { selection = .category(item.id) }
        }
        Divider()
        Button("분류 관리", systemImage: "folder", action: onManage)
    }

    private var favorites: some View {
        Button { favoritesOnly.toggle() } label: {
            label(sidebar ? "즐겨찾기" : "", symbol: favoritesOnly ? "star.fill" : "star", selected: favoritesOnly)
                .frame(minWidth: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("즐겨찾기")
        .accessibilityIdentifier("\(identifierPrefix)-task-favorites")
        .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
    }

    private func chip(_ title: String, symbol: String?, filter: Filter, parent: Bool = false) -> some View {
        let selected = selection == filter
        return Button { selection = filter } label: {
            label(title, symbol: symbol, selected: selected, parent: parent)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(identifierPrefix)-filter-\(title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(filter)
    }

    private func label(_ title: String, symbol: String?, selected: Bool, parent: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).frame(minWidth: 18) }
            if !title.isEmpty { Text(title).lineLimit(sidebar ? 2 : 1) }
            if sidebar { Spacer(minLength: 0) }
            if selected && !title.isEmpty { Image(systemName: "checkmark").font(.caption.bold()) }
        }
        .font(.subheadline.weight(selected || parent ? .semibold : .regular))
        .foregroundStyle(selected || parent ? AppTheme.accent : AppTheme.primaryText)
        .padding(.horizontal, sidebar ? 10 : 8)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 38)
        .background(selected ? AppTheme.accent.opacity(0.14) : sidebar ? Color.clear : AppTheme.input,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
#endif
