import SwiftUI
import UIKit

enum AppTheme {
    // Related jewel and warm tones. No blue. Each color has a lighter value for dark mode
    // and a deeper value for light mode so text stays easy to read in both.
    static let accent = dynamic(dark: (0.80, 0.48, 0.24, 1), light: (0.68, 0.36, 0.16, 1))          // copper
    static let accentSecondary = dynamic(dark: (0.20, 0.58, 0.42, 1), light: (0.10, 0.46, 0.34, 1)) // jade
    static let jade = accentSecondary
    static let rose = dynamic(dark: (0.80, 0.30, 0.38, 1), light: (0.72, 0.24, 0.34, 1))
    static let plum = dynamic(dark: (0.74, 0.54, 0.82, 1), light: (0.48, 0.28, 0.58, 1))
    static let gold = dynamic(dark: (0.93, 0.76, 0.42, 1), light: (0.66, 0.44, 0.10, 1))
    static let orange = dynamic(dark: (0.86, 0.48, 0.20, 1), light: (0.70, 0.38, 0.12, 1))
    static let teal = dynamic(dark: (0.17, 0.56, 0.46, 1), light: (0.09, 0.45, 0.36, 1))
    static let pink = rose
    static let indigo = plum
    static let success = dynamic(dark: (0.19, 0.59, 0.42, 1), light: (0.10, 0.48, 0.34, 1))
    static let warning = dynamic(dark: (0.88, 0.60, 0.26, 1), light: (0.66, 0.42, 0.10, 1))
    static let danger = dynamic(dark: (0.82, 0.30, 0.28, 1), light: (0.74, 0.22, 0.24, 1))

    // Text: soft warm off-white in dark mode and deep warm charcoal in light mode.
    // Secondary text is a readable warm gray, not glaring.
    static let text = dynamic(dark: (0.985, 0.980, 0.970, 1), light: (0.13, 0.12, 0.11, 1))
    static let textSecondary = dynamic(dark: (0.76, 0.74, 0.71, 1), light: (0.38, 0.36, 0.34, 1))

    // Screen and card colors. Dark mode is deep charcoal with a slight warm tint.
    // Light mode is a warm off-white.
    static let backgroundTop = dynamic(dark: (0.058, 0.052, 0.058, 1), light: (0.975, 0.965, 0.955, 1))
    static let backgroundBottom = dynamic(dark: (0.020, 0.018, 0.021, 1), light: (0.945, 0.930, 0.920, 1))
    static let glowWarm = dynamic(dark: (0.72, 0.45, 0.20, 0.055), light: (0.72, 0.48, 0.22, 0.08))
    static let glowPlum = dynamic(dark: (0.55, 0.32, 0.52, 0.045), light: (0.55, 0.36, 0.50, 0.06))
    static let card = dynamic(dark: (0.095, 0.088, 0.096, 1), light: (1.00, 1.00, 1.00, 1))
    static let cardTop = dynamic(dark: (0.118, 0.108, 0.119, 1), light: (1.00, 1.00, 0.995, 1))
    static let cardBottom = dynamic(dark: (0.074, 0.068, 0.076, 1), light: (0.975, 0.968, 0.960, 1))
    static let cardBorder = dynamic(dark: (0.66, 0.52, 0.38, 0.30), light: (0.62, 0.50, 0.38, 0.30))
    static let cardGlow = dynamic(dark: (0.45, 0.30, 0.16, 0.18), light: (0.40, 0.30, 0.22, 0.14))
    static let separator = dynamic(dark: (0.50, 0.45, 0.40, 0.30), light: (0.74, 0.70, 0.66, 0.45))
    static let tabBar = dynamic(dark: (0.042, 0.038, 0.043, 1), light: (0.980, 0.974, 0.968, 1))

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

/// Deep charcoal gradient with a very soft warm and plum glow. It follows the phone light or dark mode.
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.backgroundTop, AppTheme.backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [AppTheme.glowWarm, .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 460
            )
            RadialGradient(
                colors: [AppTheme.glowPlum, .clear],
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
                        colors: [AppTheme.cardBorder, AppTheme.accent.opacity(0.24)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: AppTheme.cardGlow, radius: 12, x: 0, y: 6)
    }
}

/// Creates a color from a six-digit hex string such as "f29513" for repository labels.
extension Color {
    init(hex: String, fallback: Color) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            self = fallback
            return
        }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self = Color(red: red, green: green, blue: blue)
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
                .foregroundStyle(AppTheme.text)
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
