import SwiftUI

/// Token màu theo vai trò — Aqua 2027 làm mặc định (đã chốt 12/12/2026, theo README
/// repo GitHub và Figma "V7 / Semantic": primary #075D56, canvas #F3F8F6,
/// dark canvas #111521, dark primary #7DDBD0). Bảng xanh dương 2027 của handoff mục 2
/// được giữ làm phương án dự phòng `ThemePalette.handoffBlue2027`; đổi palette chỉ cần
/// đặt lại `AppTheme.active`.
public struct ThemePalette: Sendable {
    public var appBackground: Color
    public var surface: Color
    public var textPrimary: Color
    public var textSecondary: Color
    public var primaryButton: Color
    public var onPrimaryButton: Color
    public var selectedText: Color
    public var selectedBackground: Color
    public var scanBackground: Color
    public var accentOrange: Color
    public var success: Color
    public var error: Color
    public var border: Color

    /// Bảng handoff mục 2 (sáng/tối qua Color(light:dark:)).
    public static let handoffBlue2027 = ThemePalette(
        appBackground: Color(light: 0xF5F6F2, dark: 0x111521),
        surface: Color(light: 0xFFFFFF, dark: 0x1B2030),
        textPrimary: Color(light: 0x131A30, dark: 0xF5F6FB),
        textSecondary: Color(light: 0x535C70, dark: 0xADB5CA),
        primaryButton: Color(light: 0x2638BB, dark: 0x3449D0),
        onPrimaryButton: .white,
        selectedText: Color(light: 0x2638BB, dark: 0xAEB8FF),
        selectedBackground: Color(light: 0xE9EDFF, dark: 0x293356),
        scanBackground: Color(light: 0x172266, dark: 0x172266),
        accentOrange: Color(light: 0xFFAC70, dark: 0xFFAC70),
        success: Color(light: 0x176344, dark: 0x85D7AE),
        error: Color(light: 0xA02D29, dark: 0xFFB4AB),
        border: Color(light: 0xDCE0E8, dark: 0x343B50)
    )

    /// Aqua 2027 — token khớp DesignSystem/Theme.swift của M0 trên GitHub
    /// (canvas/surface/ink/muted/line/primary/onPrimary/brandStrong/brandSoft).
    /// selectedBackground dark dùng accent tối #244A43 của Figma V7 dark;
    /// success/error dark dùng #5FD08A/#FF9B8F của Figma V7 dark cho đủ tương phản
    /// (bản M0 dùng cùng giá trị sáng cho danger/warn/success/focus).
    public static let aqua2027 = ThemePalette(
        appBackground: Color(light: 0xF3F8F6, dark: 0x111521),
        surface: Color(light: 0xFFFFFF, dark: 0x1B2030),
        textPrimary: Color(light: 0x142F2B, dark: 0xF5F6FB),
        textSecondary: Color(light: 0x496560, dark: 0xADB5CA),
        primaryButton: Color(light: 0x075D56, dark: 0x7DDBD0),
        onPrimaryButton: Color(light: 0xFFFFFF, dark: 0x142F2B),
        selectedText: Color(light: 0x075D56, dark: 0x7DDBD0),
        selectedBackground: Color(light: 0xD6F0E7, dark: 0x244A43),
        scanBackground: Color(light: 0x06463F, dark: 0x06463F),
        accentOrange: Color(light: 0xFFAC70, dark: 0xFFAC70),
        success: Color(light: 0x175E4C, dark: 0x5FD08A),
        error: Color(light: 0xC0392B, dark: 0xFF9B8F),
        border: Color(light: 0xE1EBE7, dark: 0x343B50)
    )
}

public enum AppTheme {
    /// Bảng màu đang dùng. Mặc định: Aqua 2027 (chốt 12/12/2026).
    public static var active: ThemePalette = .aqua2027
    public static var palette: ThemePalette { active }

    // Khoảng cách 4/8/12/16/24/32, bán kính 12–20 (handoff mục 2).
    public static let space4: CGFloat = 4
    public static let space8: CGFloat = 8
    public static let space12: CGFloat = 12
    public static let space16: CGFloat = 16
    public static let space24: CGFloat = 24
    public static let space32: CGFloat = 32
    public static let radiusCard: CGFloat = 16
    public static let radiusButton: CGFloat = 14
    public static let minTouch: CGFloat = 44
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Font {
    /// Số tiền dùng chữ số có độ rộng đều.
    static func money(_ style: Font.TextStyle = .body) -> Font {
        .system(style).monospacedDigit()
    }
    static func moneyTotal() -> Font {
        Font.system(.title).weight(.bold).monospacedDigit()
    }
}
