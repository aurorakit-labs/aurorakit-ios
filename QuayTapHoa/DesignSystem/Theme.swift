import SwiftUI

public extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

/// Aqua 2027 tokens (user decision 12/12/2026, per Figma screens).
/// Light values from the Figma "V7 / Semantic" collection; dark values for
/// canvas/surface/ink/muted/line/primary as decided. danger/warn/success/focus
/// have no separate dark token in Figma, so the same value is used in both modes.
public enum Aqua {
    public static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    public static let canvas = adaptive(light: 0xF3F8F6, dark: 0x111521)
    public static let surface = adaptive(light: 0xFFFFFF, dark: 0x1B2030)
    public static let ink = adaptive(light: 0x142F2B, dark: 0xF5F6FB)
    public static let muted = adaptive(light: 0x496560, dark: 0xADB5CA)
    public static let line = adaptive(light: 0xE1EBE7, dark: 0x343B50)
    public static let primary = adaptive(light: 0x075D56, dark: 0x7DDBD0)
    public static let onPrimary = adaptive(light: 0xFFFFFF, dark: 0x142F2B)
    public static let brandStrong = adaptive(light: 0x06463F, dark: 0x06463F)
    public static let brandSoft = adaptive(light: 0xD6F0E7, dark: 0xD6F0E7)
    public static let danger = adaptive(light: 0xC0392B, dark: 0xC0392B)
    public static let warn = adaptive(light: 0x925400, dark: 0x925400)
    public static let success = adaptive(light: 0x175E4C, dark: 0x175E4C)
    public static let focus = adaptive(light: 0x5AC8B8, dark: 0x5AC8B8)
}

/// Spacing / radius / touch metrics (Figma: 4/8/12/16/24/32, radius 12/16, CTA 56, touch 44).
public enum Space {
    public static let s4: CGFloat = 4
    public static let s8: CGFloat = 8
    public static let s12: CGFloat = 12
    public static let s16: CGFloat = 16
    public static let s24: CGFloat = 24
    public static let s32: CGFloat = 32
    public static let radius: CGFloat = 16
    public static let ctaHeight: CGFloat = 56
    public static let touch: CGFloat = 44
}

/// VND formatting: "57.500 đ" (grouping ".", tabular digits via .monospacedDigit() at call site).
public enum VND {
    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        formatter.decimalSeparator = ","
        formatter.groupingSize = 3
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    public static func format(_ value: Int64) -> String {
        let digits = formatter.string(from: NSNumber(value: value)) ?? "\(value)"
        return "\(digits) đ"
    }

    /// Parses a user-typed amount (keeps digits only; ignores ".", ",", spaces, "đ").
    public static func parse(_ text: String) -> Int64? {
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return Int64(digits)
    }
}

/// Money text with tabular figures.
public struct MoneyText: View {
    public let value: Int64
    public let font: Font

    public init(_ value: Int64, font: Font = .body) {
        self.value = value
        self.font = font
    }

    public var body: some View {
        Text(VND.format(value))
            .font(font.monospacedDigit())
    }
}

public struct PrimaryButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Aqua.onPrimary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: Space.ctaHeight)
            .background(Aqua.primary)
            .clipShape(RoundedRectangle(cornerRadius: Space.radius))
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

public struct OutlineButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Aqua.ink)
            .frame(maxWidth: .infinity)
            .frame(minHeight: Space.ctaHeight)
            .background(Aqua.surface)
            .clipShape(RoundedRectangle(cornerRadius: Space.radius))
            .overlay(RoundedRectangle(cornerRadius: Space.radius).stroke(Aqua.line, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

/// − / qty / + stepper (44pt touch targets).
public struct QtyStepper: View {
    public let quantity: Int
    public let canDecrease: Bool
    public let onDecrease: () -> Void
    public let onIncrease: () -> Void

    public init(quantity: Int, canDecrease: Bool = true, onDecrease: @escaping () -> Void, onIncrease: @escaping () -> Void) {
        self.quantity = quantity
        self.canDecrease = canDecrease
        self.onDecrease = onDecrease
        self.onIncrease = onIncrease
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button(action: onDecrease) {
                Image(systemName: "minus")
                    .frame(width: Space.touch, height: Space.touch)
                    .contentShape(Rectangle())
            }
            .disabled(!canDecrease)
            Text("\(quantity)")
                .font(.body.monospacedDigit())
                .frame(minWidth: 32)
            Button(action: onIncrease) {
                Image(systemName: "plus")
                    .frame(width: Space.touch, height: Space.touch)
                    .contentShape(Rectangle())
            }
        }
        .foregroundStyle(Aqua.ink)
        .background(Aqua.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Aqua.line, lineWidth: 1))
    }
}

public struct SearchField: View {
    @Binding public var text: String
    public let placeholder: String

    public init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self._text = text
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Aqua.muted)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Aqua.muted)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: Space.touch)
        .background(Aqua.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Aqua.line, lineWidth: 1))
    }
}
