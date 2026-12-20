import SwiftUI
import UIKit

/// Tên SF Symbol có dự phòng cho iOS 15: symbol ra đời sau iOS 15 khiến
/// Image(systemName:) vẽ khoảng trống trên máy iOS 15.
enum AppSymbol {
    static func name(_ preferred: String, fallback: String) -> String {
        UIImage(systemName: preferred) != nil ? preferred : fallback
    }

    static var receipt: String { name("receipt", fallback: "doc.text") }
    static var printerWarning: String {
        name("printer.trianglebadge.exclamationmark", fallback: "exclamationmark.triangle.fill")
    }
}

/// Component dùng chung: nút chính (mỗi màn một nút chính rõ), trường nhập, dòng sản phẩm,
/// thanh tổng tiền, stepper số lượng, trạng thái. Vùng chạm tối thiểu 44pt.
/// Hiệu ứng nhấn: thu nhỏ nhẹ + mờ đi khi chạm, để người dùng biết nút đã nhận chạm.
struct PressEffectButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    var title: String
    var systemImage: String? = nil
    var isLoading: Bool = false
    var isEnabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppTheme.space8) {
                if isLoading {
                    ProgressView().tint(AppTheme.palette.onPrimaryButton)
                } else if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title).font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: AppTheme.minTouch)
            .foregroundStyle(AppTheme.palette.onPrimaryButton)
            .background(isEnabled ? AppTheme.palette.primaryButton : AppTheme.palette.primaryButton.opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
        }
        .buttonStyle(PressEffectButtonStyle())
        .disabled(!isEnabled || isLoading)
        .accessibilityLabel(title)
    }
}

struct SecondaryButton: View {
    var title: String
    var systemImage: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppTheme.space8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: AppTheme.minTouch)
            .foregroundStyle(AppTheme.palette.selectedText)
            .background(AppTheme.palette.selectedBackground)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
        }
        .accessibilityLabel(title)
    }
}

struct MoneyText: View {
    var vnd: Int64
    var font: Font = .money()
    var color: Color = AppTheme.palette.textPrimary
    var body: some View {
        Text(Money.format(vnd)).font(font).foregroundStyle(color)
    }
}

/// Stepper +/- số lượng, vùng chạm 44pt.
/// onChange nhận delta (+1/−1) thay vì số lượng tuyệt đối: bấm nhanh liên tiếp
/// không bị mất cập nhật vì phía nhận cộng delta vào số lượng hiện tại trong giỏ.
/// Nút dùng buttonStyle borderless + contentShape để trong List mỗi nút nhận chạm riêng —
/// style mặc định trong hàng List khiến chạm vào nút +/- bị hàng nuốt mất.
struct QuantityStepper: View {
    var quantity: Int64
    var onChange: (Int64) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button {
                onChange(-1)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title2)
                    .frame(width: AppTheme.minTouch, height: AppTheme.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Giảm số lượng")
            Text("\(quantity)")
                .font(.money(.headline))
                .frame(width: 36)
                .accessibilityLabel("Số lượng \(quantity)")
            Button {
                onChange(1)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .frame(width: AppTheme.minTouch, height: AppTheme.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Tăng số lượng")
        }
        .foregroundStyle(AppTheme.palette.primaryButton)
        // Chiều rộng cố định để nút tăng/giảm thẳng hàng giữa các dòng,
        // không lệch theo độ dài số tiền của từng sản phẩm.
        .frame(width: 128)
    }
}

/// Dòng giỏ hàng dùng chung cho màn quét và giỏ hàng: cột tên co giãn,
/// cột nút tăng/giảm và cột tiền cố định nên mọi dòng luôn cân đối.
/// onQuantityChange nhận delta (+1/−1) từ QuantityStepper.
struct CartLineRow: View {
    var line: CartLine
    var onQuantityChange: (Int64) -> Void

    var body: some View {
        HStack(spacing: AppTheme.space8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.productNameSnapshot)
                    .font(.body.weight(.medium))
                    .foregroundStyle(AppTheme.palette.textPrimary)
                    .lineLimit(2)
                Text("\(Money.format(line.unitPriceVndSnapshot)) × \(line.quantity)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            QuantityStepper(quantity: line.quantity, onChange: onQuantityChange)
            MoneyText(vnd: line.lineTotalVnd, font: .money(.headline))
                .frame(width: 104, alignment: .trailing)
        }
        .padding(.vertical, AppTheme.space4)
    }
}

struct StatusBadge: View {
    var text: String
    var systemImage: String
    var color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, AppTheme.space8)
            .padding(.vertical, AppTheme.space4)
            .foregroundStyle(color)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
            .accessibilityLabel(text)
    }
}

/// Dòng sản phẩm trong danh mục/bán hàng: giá và số lượng nhìn trước mô tả phụ.
struct ProductRow: View {
    var item: ProductWithBarcode
    var quantityInCart: Int64 = 0
    var onTap: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: AppTheme.space12) {
            productAvatar
            VStack(alignment: .leading, spacing: 3) {
                Text(item.product.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppTheme.palette.textPrimary)
                    .lineLimit(2)
                if let productDescription = item.product.productDescription, !productDescription.isEmpty {
                    Text(productDescription)
                        .font(.caption)
                        .foregroundStyle(AppTheme.palette.textSecondary)
                        .lineLimit(1)
                }
                HStack(spacing: AppTheme.space8) {
                    if let barcode = item.barcode {
                        Label(barcode, systemImage: "barcode")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(AppTheme.palette.textSecondary)
                    }
                    if item.product.isHidden {
                        StatusBadge(text: "Đã ẩn", systemImage: "eye.slash", color: AppTheme.palette.textSecondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                MoneyText(vnd: item.product.priceVnd, font: .money(.headline))
                if quantityInCart > 0 {
                    StatusBadge(text: "×\(quantityInCart) trong giỏ", systemImage: "cart.fill", color: AppTheme.palette.selectedText)
                }
            }
        }
        .padding(.vertical, AppTheme.space8)
        .contentShape(Rectangle())
        .modifier(TapIfNeeded(action: onTap))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.product.name), \(Money.format(item.product.priceVnd))")
    }

    /// Hình đại diện chữ cái đầu với màu theo tên, giúp danh sách đỡ đơn điệu và dễ quét mắt.
    private var productAvatar: some View {
        let initial = item.product.name.trimmingCharacters(in: .whitespaces).first.map(String.init) ?? "?"
        return Text(initial.uppercased())
            .font(.headline.bold())
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Self.avatarColor(for: item.product.name))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    private static func avatarColor(for name: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.027, green: 0.365, blue: 0.337),
            Color(red: 0.09, green: 0.45, blue: 0.27),
            Color(red: 0.55, green: 0.35, blue: 0.0),
            Color(red: 0.13, green: 0.35, blue: 0.55),
            Color(red: 0.45, green: 0.20, blue: 0.45),
            Color(red: 0.60, green: 0.25, blue: 0.20),
        ]
        let hash = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }
}

/// Chỉ gắn tap gesture khi có hành động, tránh chặn NavigationLink bao ngoài.
private struct TapIfNeeded: ViewModifier {
    var action: (() -> Void)?
    func body(content: Content) -> some View {
        if let action {
            content.onTapGesture(perform: action)
        } else {
            content
        }
    }
}

/// Thanh tổng tiền cố định trong vùng an toàn (compact).
struct CartTotalBar: View {
    var itemCount: Int64
    var subtotalVnd: Int64
    var buttonTitle: String
    var action: () -> Void

    var body: some View {
        HStack(spacing: AppTheme.space12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(itemCount) món").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                MoneyText(vnd: subtotalVnd, font: .money(.title3))
            }
            Spacer()
            Button(action: action) {
                Text(buttonTitle)
                    .font(.headline)
                    .padding(.horizontal, AppTheme.space24)
                    .frame(minHeight: AppTheme.minTouch)
                    .foregroundStyle(AppTheme.palette.onPrimaryButton)
                    .background(AppTheme.palette.primaryButton)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
            }
            .accessibilityLabel("\(buttonTitle), tổng \(Money.format(subtotalVnd))")
        }
        .padding(AppTheme.space12)
        .background(AppTheme.palette.surface)
        .overlay(alignment: .top) { Divider().overlay(AppTheme.palette.border) }
    }
}

struct EmptyStateView: View {
    var systemImage: String
    var title: String
    var message: String
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil

    /// Icon phóng theo cỡ chữ trợ năng (Dynamic Type), giữ 44pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 44

    var body: some View {
        VStack(spacing: AppTheme.space12) {
            Image(systemName: systemImage)
                .resizable().scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .foregroundStyle(AppTheme.palette.textSecondary)
            Text(title).font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textSecondary)
                .multilineTextAlignment(.center)
            if let buttonTitle, let action {
                PrimaryButton(title: buttonTitle, action: action)
                    .padding(.top, AppTheme.space8)
            }
        }
        .padding(AppTheme.space24)
        .frame(maxWidth: .infinity)
    }
}

struct ErrorBanner: View {
    var message: String
    var retryTitle: String? = nil
    var retry: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: AppTheme.space8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.palette.error)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textPrimary)
            Spacer()
            if let retryTitle, let retry {
                Button(retryTitle, action: retry).font(.subheadline.weight(.semibold))
            }
        }
        .padding(AppTheme.space12)
        .background(AppTheme.palette.error.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusCard))
        .accessibilityLabel("Lỗi: \(message)")
    }
}

/// Trường nhập tiền VND: hiển thị định dạng, trả Int64.
struct MoneyField: View {
    var title: String
    @Binding var vnd: Int64
    var errorText: String? = nil
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.space4) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(AppTheme.palette.textPrimary)
            TextField("0", text: $text)
                .keyboardType(.numberPad)
                .font(.money(.title3))
                .padding(AppTheme.space12)
                .frame(minHeight: AppTheme.minTouch)
                .background(AppTheme.palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                .overlay(RoundedRectangle(cornerRadius: AppTheme.radiusButton)
                    .stroke(errorText == nil ? AppTheme.palette.border : AppTheme.palette.error))
                .focused($focused)
                .onChange(of: text) { newValue in
                    // Định dạng tiền ngay khi gõ (57.500), không đợi mất focus.
                    let formatted = Money.groupedInput(newValue)
                    vnd = Money.parse(formatted) ?? 0
                    if formatted != newValue { text = formatted }
                }
                .onChange(of: focused) { isFocused in
                    if !isFocused { text = vnd == 0 ? "" : Money.format(vnd).replacingOccurrences(of: " đ", with: "") }
                }
                .accessibilityLabel(title)
            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(AppTheme.palette.error)
            }
        }
        .onAppear { text = vnd == 0 ? "" : Money.format(vnd).replacingOccurrences(of: " đ", with: "") }
    }
}

extension View {
    /// Ẩn bàn phím ngay (kể cả khi trường đang focus nằm trong view con như MoneyField).
    func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// Chạm vào vùng trống ngoài ô nhập để ẩn bàn phím.
    /// Dùng simultaneousGesture để không chặn chạm vào nút/trường nhập.
    func dismissKeyboardOnTap() -> some View {
        simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
    }

    func cardStyle() -> some View {
        self
            .padding(AppTheme.space16)
            .background(AppTheme.palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusCard))
            .overlay(RoundedRectangle(cornerRadius: AppTheme.radiusCard).stroke(AppTheme.palette.border))
    }
}
