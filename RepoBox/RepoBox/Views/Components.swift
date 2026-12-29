import SwiftUI
import UIKit

enum AppTheme {
    // Vivid accents work on both light and dark backgrounds.
    static let accent = Color(red: 0.55, green: 0.36, blue: 0.96)
    static let accentSecondary = Color(red: 0.12, green: 0.68, blue: 0.94)
    static let teal = Color(red: 0.08, green: 0.76, blue: 0.68)
    static let orange = Color(red: 1.00, green: 0.56, blue: 0.20)
    static let pink = Color(red: 0.96, green: 0.32, blue: 0.62)
    static let indigo = Color(red: 0.38, green: 0.44, blue: 1.00)
    static let success = Color(red: 0.16, green: 0.78, blue: 0.50)
    static let warning = Color(red: 1.00, green: 0.62, blue: 0.20)
    static let danger = Color(red: 1.00, green: 0.34, blue: 0.42)

    // Screen and card colors. Dark mode uses deep navy and indigo. Light mode uses soft lavender.
    static let backgroundTop = dynamic(dark: (0.09, 0.09, 0.27, 1), light: (0.92, 0.94, 1.00, 1))
    static let backgroundBottom = dynamic(dark: (0.03, 0.04, 0.12, 1), light: (0.98, 0.94, 1.00, 1))
    static let glowPurple = dynamic(dark: (0.48, 0.22, 0.98, 0.50), light: (0.55, 0.40, 1.00, 0.22))
    static let glowCyan = dynamic(dark: (0.06, 0.60, 0.95, 0.38), light: (0.15, 0.70, 0.95, 0.16))
    static let card = dynamic(dark: (0.13, 0.14, 0.32, 1), light: (1.00, 1.00, 1.00, 1))
    static let cardTop = dynamic(dark: (0.16, 0.16, 0.38, 1), light: (1.00, 1.00, 1.00, 1))
    static let cardBottom = dynamic(dark: (0.10, 0.11, 0.27, 1), light: (0.97, 0.97, 1.00, 1))
    static let cardBorder = dynamic(dark: (0.55, 0.46, 1.00, 0.50), light: (0.62, 0.56, 0.98, 0.35))
    static let cardGlow = dynamic(dark: (0.30, 0.18, 0.80, 0.45), light: (0.50, 0.40, 0.98, 0.12))
    static let separator = dynamic(dark: (0.40, 0.38, 0.80, 0.35), light: (0.70, 0.68, 0.95, 0.40))
    static let tabBar = dynamic(dark: (0.06, 0.07, 0.19, 1), light: (0.97, 0.97, 1.00, 1))

    static func dynamic(
        dark: (CGFloat, CGFloat, CGFloat, CGFloat),
        light: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: value.0, green: value.1, blue: value.2, alpha: value.3)
        })
    }
}

/// Deep navy and indigo gradient with soft purple and cyan glows. It follows the phone light or dark mode.
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.backgroundTop, AppTheme.backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [AppTheme.glowPurple, .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 460
            )
            RadialGradient(
                colors: [AppTheme.glowCyan, .clear],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Puts the gradient behind a List or Form.
    func appScreenBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(AppBackground())
    }

    /// Gives list and form rows the themed card color.
    func appRowBackground(_ color: Color = AppTheme.card) -> some View {
        self.listRowBackground(color)
    }
}

struct Card<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [AppTheme.cardTop, AppTheme.cardBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [AppTheme.cardBorder, AppTheme.accentSecondary.opacity(0.30)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: AppTheme.cardGlow, radius: 12, x: 0, y: 6)
    }
}

struct Pill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.20), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 1))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.danger)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(AppTheme.danger.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.danger.opacity(0.35), lineWidth: 1)
        )
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
    }
}
