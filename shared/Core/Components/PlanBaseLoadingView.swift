#if os(iOS) || os(macOS)
import SwiftUI

/// A lightweight, decorative loading scene. It never owns or delays startup.
public struct PlanBaseLoadingView: View {
    @AppStorage(AppTheme.storageKey) private var themeID = AppThemePreset.defaultID
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnimating = false

    public init() {}

    private var preset: AppThemePreset { AppThemePreset.preset(for: themeID) }
    private var colors: AppThemeColorSet {
        preset.colorSet(for: AppThemeAppearance(colorScheme: colorScheme))
    }
    private var playsMotion: Bool { !reduceMotion && scenePhase == .active }

    public var body: some View {
        GeometryReader { geometry in
            let widthScale = max(0, min(1, (geometry.size.width - 56) / 280))
            let scale = min(widthScale, dynamicTypeSize.isAccessibilitySize ? 0.7 : geometry.size.height < 520 ? 0.65 : 1.0)
            ScrollView {
                VStack(spacing: 28) {
                    illustration
                        .scaleEffect(scale)
                        .frame(width: 280 * scale, height: 190 * scale)
                        .accessibilityHidden(true)

                    VStack(spacing: 12) {
                        Text("PlanBase")
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .tracking(-1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("오늘도, 차곡차곡.")
                            .font(.title3.weight(.semibold))
                        Text("나의 계획과 기록을 준비하고 있어요")
                            .font(.subheadline)
                            .foregroundStyle(colors.secondaryText.color)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                    preparationIndicator
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 36)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(colors.primaryText.color)
        .background {
            LinearGradient(colors: [colors.backgroundTop.color, colors.backgroundBottom.color],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .preferredColorScheme(preset.preferredColorScheme)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PlanBase 준비 중")
        .accessibilityValue("계획과 기록을 준비하고 있습니다")
        .task(id: playsMotion) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isAnimating = false }
            guard playsMotion else { return }
            await Swift.Task.yield()
            guard !Swift.Task.isCancelled else { return }
            isAnimating = true
        }
    }

    private var illustration: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [colors.accentFill.color.opacity(0.18), .clear],
                                     center: .center, startRadius: 8, endRadius: 128))
                .frame(width: 264, height: 240)

            HStack(alignment: .top, spacing: 10) {
                column(color: colors.columnTodo.color, heights: [38, 28], index: 0)
                column(color: colors.doing.color, heights: [48], index: 1)
                column(color: colors.done.color, heights: [28, 38], index: 2)
            }
            .padding(16)
            .frame(width: 240, height: 148, alignment: .top)
            .background(colors.panel.color, in: RoundedRectangle(cornerRadius: 23))
            .overlay {
                RoundedRectangle(cornerRadius: 23)
                    .strokeBorder(colors.border.color.opacity(0.8), lineWidth: 1)
            }
            .shadow(color: colors.primaryText.color.opacity(0.07), radius: 18, y: 10)
            .rotationEffect(.degrees(isAnimating ? -2 : -5))
            .offset(y: isAnimating ? -5 : 2)
            .animation(floatingMotion(duration: 2.6), value: isAnimating)

            HStack(spacing: 10) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(colors.onAccent.color)
                    .frame(width: 26, height: 26)
                    .background(colors.accentFill.color, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(colors.primaryText.color.opacity(0.65)).frame(width: 62, height: 5)
                    Capsule().fill(colors.secondaryText.color.opacity(0.22)).frame(width: 42, height: 4)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(width: 154)
            .background(colors.panel.color, in: RoundedRectangle(cornerRadius: 17))
            .overlay {
                RoundedRectangle(cornerRadius: 17)
                    .strokeBorder(colors.border.color, lineWidth: 1)
            }
            .shadow(color: colors.accentFill.color.opacity(0.16), radius: 14, y: 8)
            .rotationEffect(.degrees(isAnimating ? 3 : 0))
            .offset(x: isAnimating ? 27 : 15, y: isAnimating ? 60 : 68)
            .animation(floatingMotion(duration: 2.1, delay: 0.15), value: isAnimating)

            Image(systemName: "sparkle")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(colors.resolvedAccentForeground.color)
                .scaleEffect(isAnimating ? 1.1 : 0.85)
                .opacity(isAnimating ? 0.8 : 0.4)
                .offset(x: 126, y: -68)
                .animation(floatingMotion(duration: 1.8, delay: 0.3), value: isAnimating)
        }
        .frame(width: 280, height: 190)
    }

    private func column(color: Color, heights: [CGFloat], index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule().fill(color).frame(width: 22, height: 5).padding(.bottom, 3)
            ForEach(heights.indices, id: \.self) { row in
                RoundedRectangle(cornerRadius: 9)
                    .fill(color.opacity(0.85))
                    .frame(height: heights[row])
                    .overlay {
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(colors.border.color.opacity(0.3), lineWidth: 0.5)
                    }
                    .overlay(alignment: .topLeading) {
                        Capsule().fill(colors.primaryText.color.opacity(0.15))
                            .frame(width: row == 0 ? 28 : 20, height: 3)
                            .padding(8)
                    }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .offset(y: isAnimating ? CGFloat(index - 1) * 3 : 0)
        .animation(floatingMotion(duration: 2.4, delay: Double(index) * 0.15), value: isAnimating)
    }

    private var preparationIndicator: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<3) { index in
                    Circle()
                        .fill(colors.resolvedAccentForeground.color)
                        .frame(width: 5, height: 5)
                        .opacity(isAnimating ? 1 : 0.28)
                        .offset(y: isAnimating ? -2 : 1)
                        .animation(floatingMotion(duration: 0.7, delay: Double(index) * 0.18), value: isAnimating)
                }
            }
            Text("준비 중")
                .font(.footnote.weight(.medium))
                .foregroundStyle(colors.secondaryText.color)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(colors.panel.color.opacity(0.8), in: Capsule())
        .overlay { Capsule().strokeBorder(colors.border.color.opacity(0.6), lineWidth: 1) }
    }

    private func floatingMotion(duration: Double, delay: Double = 0) -> Animation? {
        playsMotion ? .easeInOut(duration: duration).delay(delay).repeatForever(autoreverses: true) : nil
    }
}
#endif
