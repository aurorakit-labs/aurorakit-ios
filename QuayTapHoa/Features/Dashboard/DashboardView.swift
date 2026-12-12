import SwiftUI

/// S03 — Tổng quan chủ (M0 frame).
public struct DashboardView: View {
    @Environment(AppStore.self) private var store

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text(store.shop?.name ?? "Tạp hóa Minh Anh")
                        .font(.title2).bold()
                        .foregroundStyle(Aqua.ink)
                    Text("Chủ cửa hàng")
                        .font(.subheadline)
                        .foregroundStyle(Aqua.muted)
                }

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Doanh thu hôm nay")
                        .font(.subheadline)
                        .foregroundStyle(Aqua.muted)
                    MoneyText(store.todayRevenue, font: .system(size: 40, weight: .bold))
                        .foregroundStyle(Aqua.ink)
                    Text("\(store.todayOrderCount) đơn hôm nay")
                        .font(.subheadline)
                        .foregroundStyle(Aqua.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.s16)
                .background(Aqua.surface)
                .clipShape(RoundedRectangle(cornerRadius: Space.radius))
                .overlay(RoundedRectangle(cornerRadius: Space.radius).stroke(Aqua.line, lineWidth: 1))

                HStack(spacing: Space.s16) {
                    quickAction(title: "Quét tính tiền", subtitle: "Quét mã để tính tiền ngay", icon: "barcode.viewfinder", primary: true) {
                        store.selectedTab = .scan
                    }
                    quickAction(title: "Danh mục xem giá", subtitle: "Tìm hàng theo tên hoặc mã", icon: "list.bullet", primary: false) {
                        store.selectedTab = .catalog
                    }
                }

                Text("Dữ liệu demo: Tạp hóa Minh Anh — Mì Hảo Hảo 4.500 đ, Coca-Cola 10.000 đ, Oreo 15.000 đ.")
                    .font(.caption)
                    .foregroundStyle(Aqua.muted)
            }
            .padding(Space.s16)
        }
        .background(Aqua.canvas)
        .navigationTitle("Tổng quan")
    }

    private func quickAction(title: String, subtitle: String, icon: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.s8) {
                Image(systemName: icon)
                    .font(.title2)
                Text(title).font(.headline)
                Text(subtitle).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.s16)
            .foregroundStyle(primary ? Aqua.onPrimary : Aqua.ink)
            .background(primary ? Aqua.primary : Aqua.surface)
            .clipShape(RoundedRectangle(cornerRadius: Space.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Space.radius)
                    .stroke(primary ? Color.clear : Aqua.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
