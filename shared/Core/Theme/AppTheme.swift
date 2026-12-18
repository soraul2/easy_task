import Foundation
import Observation
import SwiftUI

@available(watchOS 11, *)
public struct ThemeColorToken: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = Int(cleaned, radix: 16) ?? 0
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    public var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()),
               Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    public var relativeLuminance: Double {
        func convert(_ value: Double) -> Double {
            if value <= 0.03928 {
                return value / 12.92
            }
            return pow((value + 0.055) / 1.055, 2.4)
        }

        return 0.2126 * convert(red) + 0.7152 * convert(green) + 0.0722 * convert(blue)
    }

    public func contrastRatio(to other: ThemeColorToken) -> Double {
        let lighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

@available(watchOS 11, *)
public enum AppThemeAppearance: CaseIterable {
    case light
    case dark

    public init(colorScheme: ColorScheme) {
        self = colorScheme == .light ? .light : .dark
    }
}

@available(watchOS 11, *)
public struct AppThemeColorSet: Hashable, Sendable {
    public var backgroundTop: ThemeColorToken
    public var backgroundMiddle: ThemeColorToken?
    public var backgroundBottom: ThemeColorToken
    public var panel: ThemeColorToken
    public var input: ThemeColorToken
    public var floatingBar: ThemeColorToken
    public var border: ThemeColorToken

    public var primaryText: ThemeColorToken
    public var secondaryText: ThemeColorToken
    public var cardText: ThemeColorToken
    public var cardMutedText: ThemeColorToken
    public var eventText: ThemeColorToken

    public var accentFill: ThemeColorToken
    public var onAccent: ThemeColorToken
    public var accentOnLight: ThemeColorToken
    public var accentOnDark: ThemeColorToken
    public var semanticRed: ThemeColorToken

    public var selectedTab: ThemeColorToken
    public var columnTodo: ThemeColorToken
    public var columnDoing: ThemeColorToken
    public var columnDone: ThemeColorToken
    public var todo: ThemeColorToken
    public var doing: ThemeColorToken
    public var done: ThemeColorToken
    public var event: ThemeColorToken
    public var eventPalette: [ThemeColorToken]
    /// An opaque strip background keeps category colors on the calendar symbol.
    /// Other themes tint the whole label with the event color.
    public var boardEventBackground: ThemeColorToken?

    var backgroundStops: [ThemeColorToken] {
        if let backgroundMiddle {
            return [backgroundTop, backgroundMiddle, backgroundBottom]
        }
        return [backgroundTop, backgroundBottom]
    }

    public func backgroundGradient(from start: UnitPoint = .top, to end: UnitPoint = .bottom) -> LinearGradient {
        LinearGradient(colors: backgroundStops.map(\.color), startPoint: start, endPoint: end)
    }

    public var accentForeground: ThemeColorToken {
        panel.relativeLuminance < 0.5 ? accentOnDark : accentOnLight
    }

    /// Live Activities use system-owned surfaces even when the app theme is fixed.
    public func accent(forSystemAppearance appearance: AppThemeAppearance) -> ThemeColorToken {
        appearance == .dark ? accentOnDark : accentOnLight
    }

    /// Resolve a faded event to an opaque surface before choosing its text color.
    /// Applying opacity only in the view would invalidate the foreground contrast.
    public func eventBackground(at index: Int, isDimmed: Bool = false) -> ThemeColorToken {
        let color = eventPalette.indices.contains(index) ? eventPalette[index] : event
        guard isDimmed else { return color }
        return ThemeColorToken(red: color.red * 0.52 + panel.red * 0.48,
                               green: color.green * 0.52 + panel.green * 0.48,
                               blue: color.blue * 0.52 + panel.blue * 0.48)
    }

    public var resolvedDoneForeground: ThemeColorToken {
        resolvedCardForeground(on: done)
    }

    public var resolvedEventForeground: ThemeColorToken {
        resolvedEventForeground(on: event)
    }

    /// Authored for every supported surface; never desaturate the brand color at runtime.
    public var resolvedAccentForeground: ThemeColorToken {
        accentForeground
    }

    public func resolvedCardForeground(on background: ThemeColorToken) -> ThemeColorToken {
        resolvedForeground(
            on: background,
            preferred: [cardText, primaryText]
        )
    }

    public func resolvedEventForeground(on background: ThemeColorToken) -> ThemeColorToken {
        resolvedForeground(
            on: background,
            preferred: [eventText, primaryText]
        )
    }

    public func resolvedSemanticForeground(
        _ preferred: ThemeColorToken,
        on background: ThemeColorToken
    ) -> ThemeColorToken {
        resolvedForeground(
            on: background,
            preferred: [preferred, primaryText]
        )
    }

    private func resolvedForeground(
        on background: ThemeColorToken,
        preferred: [ThemeColorToken]
    ) -> ThemeColorToken {
        let fallbackCandidates = [
            ThemeColorToken(hex: "#000000"),
            ThemeColorToken(hex: "#FFFFFF")
        ]
        let candidates = preferred + fallbackCandidates
        if let accessible = candidates.first(where: {
            $0.contrastRatio(to: background) >= 4.5
        }) {
            return accessible
        }
        return candidates.max(by: {
            $0.contrastRatio(to: background) < $1.contrastRatio(to: background)
        }) ?? ThemeColorToken(hex: "#FFFFFF")
    }
}


@MainActor @Observable
@available(watchOS 11, *)
private final class AppThemeRuntime {
    var id: String
    var appearance: AppThemeAppearance = .light
    var accent: ThemeColorToken

    init() {
        let storedID = UserDefaults.standard.string(forKey: AppTheme.storageKey) ?? AppThemePreset.defaultID
        id = storedID
        accent = AppThemePreset.preset(for: storedID).colorSet(for: .light).resolvedAccentForeground
    }
}

@MainActor
@available(watchOS 11, *)
public enum AppTheme {
    public nonisolated static let storageKey = "todoAppThemeID"
    public nonisolated static let defaultMigrationKey = "todoAppThemeDefaultMigrationVersion"
    public nonisolated static let currentDefaultMigrationVersion = 2
    private static let runtime = AppThemeRuntime()

    public static var current: AppThemePreset {
        AppThemePreset.preset(for: runtime.id)
    }

    public static var colors: AppThemeColorSet {
        current.colorSet(for: runtime.appearance)
    }

    public static func activate(_ id: String, colorScheme: ColorScheme) {
        runtime.id = AppThemePreset.preset(for: id).id
        runtime.appearance = AppThemeAppearance(colorScheme: colorScheme)
        runtime.accent = colors.resolvedAccentForeground
        UserDefaults.standard.set(runtime.id, forKey: storageKey)
    }

    public static func migrateStoredDefaultIfNeeded(_ id: String) -> String {
        let migrationVersion = UserDefaults.standard.integer(forKey: defaultMigrationKey)
        guard migrationVersion < currentDefaultMigrationVersion else {
            return id
        }

        UserDefaults.standard.set(currentDefaultMigrationVersion, forKey: defaultMigrationKey)
        // A valid explicit choice must survive even if the old default marker is absent.
        let preservedID = ThemePreferenceRules.isKnownThemeID(id) ? id : AppThemePreset.defaultID
        UserDefaults.standard.set(preservedID, forKey: storageKey)
        return preservedID
    }

    public static var background: LinearGradient {
        colors.backgroundGradient()
    }

    public static var primaryText: Color { colors.primaryText.color }
    public static var secondaryText: Color { colors.secondaryText.color }
    public static var calendarHolidayText: Color {
        colors.resolvedSemanticForeground(
            colors.semanticRed,
            on: colors.panel
        ).color
    }
    public static var border: Color { colors.border.color }

    public static var selectedTab: Color { colors.selectedTab.color }
    public static var floatingBar: Color { colors.floatingBar.color.opacity(0.96) }
    public static var panel: Color { colors.panel.color }
    public static var input: Color { colors.input.color }

    public static var columnTodo: Color { colors.columnTodo.color }
    public static var columnDoing: Color { colors.columnDoing.color }
    public static var columnDone: Color { colors.columnDone.color }

    public static var todo: Color { colors.todo.color }
    public static var doing: Color { colors.doing.color }
    public static var done: Color { colors.done.color }
    public static var doneForeground: Color { colors.resolvedDoneForeground.color }
    public static var event: Color { colors.event.color }
    public static var accent: Color { runtime.accent.color }
    public static var accentFill: Color { colors.accentFill.color }
    public static var onAccent: Color { colors.onAccent.color }
    public static var eventText: Color { colors.resolvedEventForeground.color }
    public static var eventForeground: Color { colors.resolvedEventForeground.color }
    public static var cardText: Color { colors.cardText.color }
    public static var cardMutedText: Color { colors.cardMutedText.color }

    public static func eventColor(at index: Int) -> Color {
        let palette = colors.eventPalette
        guard palette.indices.contains(index) else {
            return colors.event.color
        }
        return palette[index].color
    }

    public static func eventForeground(at index: Int) -> Color {
        let palette = colors.eventPalette
        let background = palette.indices.contains(index) ? palette[index] : colors.event
        return colors.resolvedEventForeground(on: background).color
    }
}
