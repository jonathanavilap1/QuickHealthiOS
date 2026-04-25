import SwiftUI

enum AppTheme {
    static let brandBlue = Color(red: 0.05, green: 0.36, blue: 0.92)
    static let brandBlueDark = Color(red: 0.03, green: 0.23, blue: 0.66)
    static let brandBlueSoft = Color(red: 0.90, green: 0.95, blue: 1.0)

    static func appBackground(for scheme: ColorScheme) -> Color {
        Color.white
    }

    static func surface(for scheme: ColorScheme) -> Color {
        Color.white
    }

    static func elevatedSurface(for scheme: ColorScheme) -> Color {
        Color.white
    }

    static func inputBackground(for scheme: ColorScheme) -> Color {
        Color(red: 0.96, green: 0.98, blue: 1.0)
    }

    static func border(for scheme: ColorScheme) -> Color {
        Color(red: 0.05, green: 0.15, blue: 0.32).opacity(0.10)
    }

    static func primaryText(for scheme: ColorScheme) -> Color {
        Color(red: 0.04, green: 0.06, blue: 0.10)
    }

    static func secondaryText(for scheme: ColorScheme) -> Color {
        Color(red: 0.35, green: 0.40, blue: 0.48)
    }

    static func accent(for scheme: ColorScheme) -> Color {
        brandBlue
    }

    static func danger(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .dark:
            return Color(red: 1.00, green: 0.56, blue: 0.56)
        default:
            return Color(red: 0.82, green: 0.21, blue: 0.21)
        }
    }

    static func cardShadow(for scheme: ColorScheme) -> Color {
        Color(red: 0.04, green: 0.13, blue: 0.25).opacity(0.08)
    }

    static func brandPrimaryText(for scheme: ColorScheme) -> Color {
        primaryText(for: scheme)
    }

    static func brandSecondaryText(for scheme: ColorScheme) -> Color {
        secondaryText(for: scheme)
    }

    static func brandProgressTrack(for scheme: ColorScheme) -> Color {
        Color(red: 0.86, green: 0.91, blue: 0.98)
    }

    static func panelBorder(for scheme: ColorScheme) -> Color {
        brandBlue.opacity(0.14)
    }

    static func primaryActionGradient(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [
                brandBlue,
                brandBlueDark
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func loginGradient(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [
                Color.white,
                Color(red: 0.98, green: 0.99, blue: 1.0),
                brandBlueSoft
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct AppBackground: View {
    let colorScheme: ColorScheme

    var body: some View {
        ZStack {
            AppTheme.loginGradient(for: colorScheme)

            LinearGradient(
                colors: [
                    AppTheme.accent(for: colorScheme).opacity(0.10),
                    Color.white.opacity(0.28),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .center
            )
        }
    }
}

struct AppCardStyle: ViewModifier {
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppTheme.surface(for: colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                    )
                    .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 10, x: 0, y: 5)
            )
    }
}

extension View {
    func appCard(in colorScheme: ColorScheme) -> some View {
        modifier(AppCardStyle(colorScheme: colorScheme))
    }
}
