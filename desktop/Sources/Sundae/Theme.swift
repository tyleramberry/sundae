import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Brand palette from src/app/globals.css and src/lib/brand/flavors.ts.
enum Theme {
    static let canvas = Color(hex: 0xFAF7F2)
    static let surface = Color(hex: 0xF0EBE3)
    static let border = Color(hex: 0xDDD6CC)
    static let ink = Color(hex: 0x1C1917)
    static let inkSecondary = Color(hex: 0x78716C)
    static let inkMuted = Color(hex: 0xC4BAB1)
    static let night = Color(hex: 0x14100D)
    static let strawberry = Color(hex: 0xFF5C8A)
    static let pistachio = Color(hex: 0x8DBF6F)
    static let accent = Color(hex: 0x5C8060)
    static let warning = Color(hex: 0xB45309)
    static let danger = Color(hex: 0xDC2626)

    static let flavors: [Color] = [
        Color(hex: 0xFF5C8A), // strawberry
        Color(hex: 0x7FB35F), // pistachio
        Color(hex: 0xE3A33B), // caramel
        Color(hex: 0x6C7FE0), // blueberry
        Color(hex: 0x3FB39E), // mint
        Color(hex: 0xA46BD6), // grape
    ]

    static func flavor(_ index: Int) -> Color {
        flavors[((index % flavors.count) + flavors.count) % flavors.count]
    }

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }

    static func typeColor(_ type: String) -> Color {
        switch type {
        case "habit": return Color(hex: 0x5C8060)
        case "goal": return Color(hex: 0x4F63C9)
        default: return inkSecondary
        }
    }
}

struct TypeBadge: View {
    let type: String

    var body: some View {
        Text(type.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.typeColor(type))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Theme.typeColor(type).opacity(0.12), in: Capsule())
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(Theme.danger)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(color.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().stroke(Theme.border))
            .background(Color.white.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

extension Double {
    var percentLabel: String { "\(Int(rounded()))%" }
}
