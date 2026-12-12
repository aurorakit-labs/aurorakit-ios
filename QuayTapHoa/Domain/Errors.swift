import Foundation

/// Lỗi nghiệp vụ chuẩn theo domain-v1 mục 11.
public enum DomainError: Error, Equatable, Sendable {
    case emptyCart
    case discountExceedsSubtotal
    case insufficientCash
    case duplicateBarcode(code: String)
    case invalidPrice
    case invalidName
    case invalidQuantity
    case productNotFound(code: String)
    case permissionDenied
    case proRequired
    case backupInvalid(reason: String)
    case printUnknown
    case shopNotFound
    case orderNotFound
    case orderAlreadyCancelled
    case transferNotConfirmed
    case paymentAccountMissing
    case paymentAccountInvalid(reason: String)
    case customerInfoInvalid(reason: String)
    case overflow

    public var code: String {
        switch self {
        case .emptyCart: return "EMPTY_CART"
        case .discountExceedsSubtotal: return "DISCOUNT_EXCEEDS_SUBTOTAL"
        case .insufficientCash: return "INSUFFICIENT_CASH"
        case .duplicateBarcode: return "DUPLICATE_BARCODE"
        case .invalidPrice: return "INVALID_PRICE"
        case .invalidName: return "INVALID_NAME"
        case .invalidQuantity: return "INVALID_QUANTITY"
        case .productNotFound: return "PRODUCT_NOT_FOUND"
        case .permissionDenied: return "PERMISSION_DENIED"
        case .proRequired: return "PRO_REQUIRED"
        case .backupInvalid: return "BACKUP_INVALID"
        case .printUnknown: return "PRINT_UNKNOWN"
        case .shopNotFound: return "SHOP_NOT_FOUND"
        case .orderNotFound: return "ORDER_NOT_FOUND"
        case .orderAlreadyCancelled: return "ORDER_ALREADY_CANCELLED"
        case .transferNotConfirmed: return "TRANSFER_NOT_CONFIRMED"
        case .paymentAccountMissing: return "PAYMENT_ACCOUNT_MISSING"
        case .paymentAccountInvalid: return "PAYMENT_ACCOUNT_INVALID"
        case .customerInfoInvalid: return "CUSTOMER_INFO_INVALID"
        case .overflow: return "INVALID_PRICE"
        }
    }

    /// Thông điệp tiếng Việt hiển thị cho người dùng.
    public var userMessage: String {
        switch self {
        case .emptyCart:
            return "Giỏ hàng đang trống. Hãy thêm sản phẩm trước khi thanh toán."
        case .discountExceedsSubtotal:
            return "Giảm giá không được lớn hơn tạm tính."
        case .insufficientCash:
            return "Tiền khách đưa chưa đủ. Hãy nhập thêm hoặc giảm giảm giá."
        case .duplicateBarcode(let code):
            return "Mã \(code) đã được dùng cho sản phẩm khác trong cửa hàng này."
        case .invalidPrice:
            return "Giá không hợp lệ. Giá phải là số nguyên VND từ 0 trở lên."
        case .invalidName:
            return "Tên sản phẩm không được để trống."
        case .invalidQuantity:
            return "Số lượng phải lớn hơn 0."
        case .productNotFound(let code):
            return "Không tìm thấy sản phẩm với mã \(code)."
        case .permissionDenied:
            return "Vai trò hiện tại không có quyền thực hiện thao tác này."
        case .proRequired:
            return "Tính năng này cần gói Pro."
        case .backupInvalid(let reason):
            return "File sao lưu không hợp lệ: \(reason)"
        case .printUnknown:
            return "Chưa rõ kết quả in. Hãy kiểm tra giấy rồi bấm In lại nếu cần."
        case .shopNotFound:
            return "Không tìm thấy cửa hàng."
        case .orderNotFound:
            return "Không tìm thấy đơn hàng."
        case .orderAlreadyCancelled:
            return "Đơn này đã được hủy trước đó."
        case .transferNotConfirmed:
            return "Hãy xác nhận đã nhận đủ tiền chuyển khoản trước khi lưu đơn."
        case .paymentAccountMissing:
            return "Chưa cấu hình tài khoản nhận VietQR cho cửa hàng này."
        case .paymentAccountInvalid(let reason):
            return reason
        case .customerInfoInvalid(let reason):
            return reason
        case .overflow:
            return "Số tiền quá lớn, vượt giới hạn tính toán."
        }
    }
}
