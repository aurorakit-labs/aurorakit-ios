import SwiftUI

/// Lớp tương thích iOS 15: app chính chạy từ iOS 15, tính năng iOS 16/17
/// được bọc availability tại đây để phần còn lại của app không rải #available.
/// Widget + Live Activity giữ mức tối thiểu iOS 16.1 ở target riêng.

// MARK: - Điều hướng

/// Thay NavigationStack (iOS 16) bằng NavigationView kiểu stack để giữ giao
/// diện hiện tại trên iPhone, iPad và trong sheet ở iOS 15.
struct CompatNavigationView<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationView {
            content()
        }
        .navigationViewStyle(.stack)
    }
}

extension View {
    /// Thay navigationDestination(isPresented:) (iOS 16): liên kết ẩn kích hoạt
    /// bằng cùng binding Bool, giữ nguyên ngữ nghĩa đẩy màn hình.
    func compatNavigationDestination<Destination: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        background(
            NavigationLink(destination: destination(), isActive: isPresented) {
                EmptyView()
            }
            .hidden()
        )
    }

    /// Thay navigationDestination(item:) (iOS 16): item khác nil thì đẩy màn
    /// hình; quay lại (isActive = false) thì xóa item, giống bản gốc.
    func compatNavigationDestination<Item: Identifiable, Destination: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        background(
            NavigationLink(
                destination: Group {
                    if let value = item.wrappedValue {
                        destination(value)
                    }
                },
                isActive: Binding(
                    get: { item.wrappedValue != nil },
                    set: { if !$0 { item.wrappedValue = nil } }
                )
            ) {
                EmptyView()
            }
            .hidden()
        )
    }

    /// scrollDismissesKeyboard (iOS 16): iOS 15 bỏ qua (app đã có chạm-vùng-trống ẩn bàn phím).
    @ViewBuilder
    func compatScrollDismissesKeyboard() -> some View {
        if #available(iOS 16.0, *) {
            scrollDismissesKeyboard(.immediately)
        } else {
            self
        }
    }

    /// presentationDetents [.medium, .large] (iOS 16): iOS 15 dùng sheet thường.
    @ViewBuilder
    func compatMediumLargeDetents() -> some View {
        if #available(iOS 16.0, *) {
            presentationDetents([.medium, .large])
        } else {
            self
        }
    }
}

// MARK: - Chia sẻ (ShareLink iOS 16 → UIActivityViewController)

/// Nút chia sẻ thay ShareLink: mở bảng chia sẻ hệ thống với các item cho trước
/// (văn bản phiếu, file PDF/PNG). Hoạt động giống nhau trên iOS 15 và iOS mới.
struct CompatShareButton<Label: View>: View {
    var items: [Any]
    @ViewBuilder var label: () -> Label
    @State private var presented = false

    var body: some View {
        Button {
            presented = true
        } label: {
            label()
        }
        .sheet(isPresented: $presented) {
            CompatActivityView(items: items)
        }
    }
}

private struct CompatActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - LabeledContent (iOS 16)

/// Dòng nhãn–giá trị thay LabeledContent: iOS 16+ dùng bản gốc, iOS 15 dùng
/// HStack nhãn trái + giá trị phải (giữ bố cục Form/List như cũ).
struct CompatLabeledContent<Value: View>: View {
    var label: String
    var value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    init(_ label: String, value: String) where Value == Text {
        self.label = label
        self.value = Text(value)
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            LabeledContent {
                value
            } label: {
                Text(label)
            }
        } else {
            HStack {
                Text(label)
                Spacer()
                value
                    .foregroundStyle(AppTheme.palette.textSecondary)
            }
        }
    }
}

// MARK: - TextField đa dòng (axis .vertical iOS 16)

/// Trường nhập nhiều dòng thay TextField(axis: .vertical): iOS 16+ dùng bản
/// gốc kèm lineLimit; iOS 15 dùng TextEditor có placeholder phủ và chiều cao
/// theo khoảng dòng. Giữ nguyên binding và nhãn trợ năng ở điểm gọi.
struct CompatMultilineTextField: View {
    var placeholder: String
    @Binding var text: String
    var lineRange: ClosedRange<Int> = 1...3

    var body: some View {
        if #available(iOS 16.0, *) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(lineRange)
        } else {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .frame(minHeight: CGFloat(lineRange.lowerBound) * 22 + 12,
                           maxHeight: CGFloat(lineRange.upperBound) * 22 + 12)
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(AppTheme.palette.textSecondary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}
