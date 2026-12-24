import Combine
import SwiftData
import SwiftUI

@available(watchOS 11, *)
private extension CarryoverBatch {
    var confirmationTitle: String {
        switch action {
        case .moveToToday:
            "작업 \(count)개를 오늘로 이월할까요?"
        case .complete:
            upcomingReminderCount > 0
                ? "예정된 알림이 있습니다"
                : "작업 \(count)개를 원래 날짜에 완료할까요?"
        }
    }

    var confirmationMessage: String {
        switch action {
        case .moveToToday:
            return "오늘의 할 일로 옮기면 원래 날짜에는 작업이 남지 않아요."
        case .complete:
            let summary = "작업 \(count)개를 각각 원래 계획한 날짜에 완료로 기록해요."
            guard upcomingReminderCount > 0 else {
                return "각 작업은 원래 계획한 날짜에 완료로 기록되고 이월함에서 사라져요."
            }
            return summary + " \(upcomingReminderCount)개의 작업에 예정된 알림은 중지되고 설정 기록은 남아요."
        }
    }
}

@available(watchOS 11, *)
public extension View {
    func carryoverBatchConfirmation(
        _ request: Binding<CarryoverBatch?>,
        onConfirm: @escaping (CarryoverBatch) -> Void
    ) -> some View {
        alert(
            request.wrappedValue?.confirmationTitle ?? "",
            isPresented: Binding(
                get: { request.wrappedValue != nil },
                set: { if !$0 { request.wrappedValue = nil } }
            ),
            presenting: request.wrappedValue
        ) { batch in
            Button("취소", role: .cancel) {}
            if batch.action == .complete {
                Button("\(batch.count)개 완료", role: .destructive) { onConfirm(batch) }
            } else {
                Button("\(batch.count)개 이월") { onConfirm(batch) }
            }
        } message: { batch in
            Text(batch.confirmationMessage)
        }
    }
}

@available(watchOS 11, *)
public struct CarryoverCountBadge: View {
    public var session: CarryoverInboxSession?

    public init(session: CarryoverInboxSession?) { self.session = session }

    public var body: some View {
        HStack(spacing: 4) {
            if let session, session.count > 0 {
                Text(session.count > 99 ? "99+" : "\(session.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppTheme.input, in: Capsule())
                if session.newCount > 0 {
                    Circle().fill(AppTheme.accent).frame(width: 6, height: 6)
                }
            }
            if session?.errorMessage != nil {
                Image(systemName: "exclamationmark.circle").font(.caption)
            }
        }
        .foregroundStyle(AppTheme.primaryText)
        .accessibilityHidden(true)
    }
}

@available(watchOS 11, *)
public struct CarryoverArrivalBanner: View {
    public var session: CarryoverInboxSession
    public var onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(session: CarryoverInboxSession, onOpen: @escaping () -> Void) {
        self.session = session
        self.onOpen = onOpen
    }

    public var body: some View {
        if !session.bannerKeys.isEmpty {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) { message; actions }
                } else {
                    HStack(spacing: 12) { message; Spacer(minLength: 0); actions }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(AppTheme.border, lineWidth: 1) }
            .accessibilityIdentifier("carryover-arrival-banner")
            .onAppear { session.didDisplayBanner() }
            .onChange(of: session.bannerKeys) { _, _ in session.didDisplayBanner() }
        }
    }

    private var message: some View {
        Text("이월함에 새 작업 \(session.bannerKeys.count)개가 있어요")
            .font(.callout)
            .foregroundStyle(AppTheme.primaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button("확인", action: onOpen)
                .font(.callout.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(minWidth: PlanBaseControlMetrics.minimumTargetSize,
                       minHeight: PlanBaseControlMetrics.minimumTargetSize)
            Button { session.dismissBanner() } label: {
                Image(systemName: "xmark")
                    .font(.callout)
                    .frame(minWidth: PlanBaseControlMetrics.minimumTargetSize,
                           minHeight: PlanBaseControlMetrics.minimumTargetSize)
            }
            .foregroundStyle(AppTheme.secondaryText)
            .accessibilityLabel("이월 안내 닫기")
        }
        .buttonStyle(.plain)
    }
}

@available(watchOS 11, *)
public struct CarryoverInboxSummary: View {
    public var session: CarryoverInboxSession

    public init(session: CarryoverInboxSession) { self.session = session }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.hasLoaded {
                Text("전체 \(session.count)개 · 새 작업 \(session.displayedNewCount)개")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("carryover-summary")
            }
            if let message = session.errorMessage {
                Text(message).font(.callout).foregroundStyle(AppTheme.secondaryText)
                Button("다시 시도") { session.refresh() }
                    .frame(minHeight: PlanBaseControlMetrics.minimumTargetSize)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(watchOS 11, *)
private struct CarryoverInboxConnection: ViewModifier {
    @Binding var session: CarryoverInboxSession?
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.planBaseContentIsActive) private var isActive
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    func body(content: Content) -> some View {
        content
            .refreshVisibleData(key: "carryover", domains: .tasks) {
                if session == nil { session = CarryoverInboxSession(context: context) }
                session?.refreshPendingChanges()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { session?.requestFullRefresh() }
            }
            .onReceive(clock) { _ in
                if isActive, scenePhase == .active, session?.todayKey != DayKey.today { session?.refresh() }
            }
    }
}

@available(watchOS 11, *)
public extension View {
    func carryoverInboxSession(_ session: Binding<CarryoverInboxSession?>) -> some View {
        modifier(CarryoverInboxConnection(session: session))
    }
}
