import SwiftUI

/// S08 — Quét mã vạch (M0): UI frame + manual code entry.
/// Real camera (AVFoundation) is M1; M0 only enters codes by hand.
public struct ScanView: View {
    @Environment(AppStore.self) private var store
    @State private var code = ""
    @State private var showingAddProduct = false
    @State private var flashOn = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Space.s16) {
                    scanFrame
                    manualEntry
                    if let unknown = store.unknownBarcode {
                        unknownBarcodeBox(unknown)
                    }
                    if let message = store.lastAddedMessage {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Aqua.success)
                    }
                }
                .padding(Space.s16)
            }

            bottomBar
        }
        .background(Aqua.canvas)
        .navigationTitle("Quét mã vạch")
        .sheet(isPresented: $showingAddProduct) {
            AddProductSheet(prefilledBarcode: store.unknownBarcode ?? "")
        }
    }

    private var scanFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Space.radius)
                .strokeBorder(Aqua.line, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .frame(height: 240)
                .background(Aqua.surface)
            VStack(spacing: Space.s8) {
                Image(systemName: "barcode.viewfinder")
                    .font(.system(size: 48))
                    .foregroundStyle(Aqua.primary)
                Text("Đang chờ quét")
                    .font(.headline)
                    .foregroundStyle(Aqua.ink)
                Text("Camera sẽ có ở M1 — dùng nhập mã tay bên dưới.")
                    .font(.caption)
                    .foregroundStyle(Aqua.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Space.radius))
    }

    private var manualEntry: some View {
        VStack(spacing: Space.s12) {
            TextField("Nhập mã vạch", text: $code)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .keyboardType(.numbersAndPunctuation)
                .padding(.horizontal, Space.s12)
                .frame(minHeight: Space.touch)
                .background(Aqua.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Aqua.line, lineWidth: 1))
            Button("Thêm vào giỏ") {
                store.addToCart(barcode: code)
                code = ""
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
            Toggle("Bật đèn", isOn: $flashOn)
                .disabled(true)
            Text("Đèn flash dùng cùng camera ở M1.")
                .font(.caption)
                .foregroundStyle(Aqua.muted)
        }
    }

    private func unknownBarcodeBox(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Mã \(code) chưa có trong danh mục.")
                .font(.subheadline)
                .foregroundStyle(Aqua.ink)
            Button("Thêm sản phẩm mới với mã này") { showingAddProduct = true }
                .buttonStyle(OutlineButtonStyle())
        }
        .padding(Space.s16)
        .background(Aqua.surface)
        .clipShape(RoundedRectangle(cornerRadius: Space.radius))
        .overlay(RoundedRectangle(cornerRadius: Space.radius).stroke(Aqua.line, lineWidth: 1))
    }

    private var bottomBar: some View {
        HStack {
            Text("\(store.itemCount) món · Tạm tính \(VND.format(store.subtotal))")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Aqua.ink)
            Spacer()
            Button("Xem giỏ · \(store.itemCount) món") { store.selectedTab = .cart }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: 220)
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s12)
        .background(Aqua.surface)
        .overlay(alignment: .top) { Divider() }
    }
}
