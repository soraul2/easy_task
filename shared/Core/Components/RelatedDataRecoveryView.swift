#if os(iOS) || os(macOS)
import ImageIO
import SwiftData
import SwiftUI

public struct RelatedDataRecoveryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var rows: [RelatedDataRecovery.Candidate] = []
    @State private var selected = Set<PersistentIdentifier>()
    @State private var generation = 0
    @State private var loading = true
    @State private var confirming = false
    @State private var notice: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("예전 동기화 과정에서 숨겨졌을 수 있는 사진과 체크리스트를 찾습니다. 숨겨진 이유를 확정할 수 없으므로 원래 기록과 내용을 확인한 뒤 선택해 주세요.")
                    if let notice { Text(notice).foregroundStyle(.secondary) }
                    if loading {
                        ProgressView("원본을 변경하지 않고 검사 중")
                    } else {
                        Button("다시 검사") { reload() }
                    }
                }
                if !loading {
                    let available = rows.filter { $0.exclusion == nil }
                    let excluded = rows.filter { $0.exclusion != nil }
                    Section("복구 후보 \(available.count)개") {
                        if available.isEmpty { Text("복구할 수 있는 항목이 없습니다.") }
                        ForEach(available) { candidate in
                            let isSelected = selected.contains(candidate.id)
                            Button {
                                if isSelected { selected.remove(candidate.id) }
                                else { selected.insert(candidate.id) }
                            } label: {
                                HStack {
                                    RecoveryLabel(candidate: candidate)
                                    Spacer()
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                        .imageScale(.large)
                                        .accessibilityHidden(true)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    if !excluded.isEmpty {
                        Section("확인이 어려워 제외된 항목 \(excluded.count)개") {
                            ForEach(excluded) { RecoveryLabel(candidate: $0) }
                        }
                    }
                }
            }
            .navigationTitle("숨겨진 기록 복구")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(selected.count)개 복구") { confirming = true }
                        .disabled(selected.isEmpty || loading)
                }
            }
            .confirmationDialog("선택한 \(selected.count)개를 원래 기록에 다시 표시할까요?",
                                isPresented: $confirming, titleVisibility: .visible) {
                Button("선택한 항목 복구") {
                    do {
                        try RelatedDataRecovery.restore(rows.filter { selected.contains($0.id) }, in: context)
                        reload("선택한 \(selected.count)개를 복구했습니다.")
                    } catch {
                        reload(error.localizedDescription)
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("복구한 내용은 동기화를 사용하는 다른 기기에도 반영됩니다. 지워진 연결은 새로 만들지 않습니다.")
            }
            .task(id: generation) {
                do {
                    let result = try await RelatedDataRecovery.inspect(in: context.container)
                    try Swift.Task.checkCancellation()
                    rows = result
                } catch is CancellationError {
                    return
                } catch {
                    notice = "검사를 마치지 못했습니다. 잠시 후 다시 시도해 주세요."
                }
                loading = false
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 560, minHeight: 420, idealHeight: 620)
        #endif
    }

    private func reload(_ message: String? = nil) {
        notice = message
        selected.removeAll()
        rows.removeAll()
        loading = true
        generation += 1
    }

}

private struct RecoveryLabel: View {
    @Environment(\.modelContext) private var context
    @State private var thumbnail: CGImage?
    let candidate: RelatedDataRecovery.Candidate

    var body: some View {
        HStack {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable().scaledToFit().frame(width: 64, height: 64)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(candidate.kind.rawValue) · \(candidate.parentLabel)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text(candidate.label)
                if let reason = candidate.exclusion {
                    Text(reason.rawValue).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: candidate.id) {
            guard candidate.kind == .photo, candidate.exclusion == nil else { return }
            let container = context.container
            let id = candidate.instanceID
            let digest = candidate.digest
            let preview = await Swift.Task.detached(priority: .utility) { () -> CGImage? in
                let reader = ModelContext(container)
                reader.autosaveEnabled = false
                let request = FetchDescriptor<DiaryAttachment>(predicate: #Predicate { $0.instanceID == id })
                guard let photo = try? reader.fetch(request).first, photo.sha256 == digest,
                      photo.supersededAt != nil,
                      let source = CGImageSourceCreateWithData(photo.data as CFData, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 192
                ] as CFDictionary)
            }.value
            if !Swift.Task.isCancelled { thumbnail = preview }
        }
    }
}
#endif
