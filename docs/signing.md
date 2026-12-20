# Ký ứng dụng (Signing) và Team ID

Project được tạo bằng XcodeGen từ `project.yml`. Mỗi lần chạy `xcodegen generate`,
file `.xcodeproj` được tạo lại từ đầu — Team bạn chọn tay trong Xcode
(Signing & Capabilities) sẽ bị xóa, và Xcode báo lỗi:

> Signing for "QuayTapHoaWidget" requires a development team.

## Cách đúng (chỉ làm một lần)

1. Tìm Team ID của bạn: Xcode → target QuayTapHoa → Signing & Capabilities →
   chọn Team của bạn; Team ID là chuỗi 10 ký tự hiện trong ngoặc, ví dụ `ABCDE12345`.
   Hoặc xem tại developer.apple.com → Account → Membership.
2. Mỗi lần tạo lại project, chạy kèm Team ID:

```sh
QTH_DEVELOPMENT_TEAM=ABCDE12345 xcodegen generate
```

Team ID của dự án này: **`599L37744U`** (team KCI Credit Information Joint Stock
Company, xác định 20/12/2026). Lệnh thực tế:

```sh
QTH_DEVELOPMENT_TEAM=599L37744U xcodegen generate
```

`project.yml` đọc biến này cho cả 3 target (app, widget, tests) nên Team
không còn bị mất sau khi generate.

## Cách nhanh khi đang kẹt

Trong Xcode, chọn target **QuayTapHoaWidget** → Signing & Capabilities →
Team → chọn team của bạn (làm tương tự cho target QuayTapHoa nếu được hỏi).
Cách này chỉ giữ được tới lần `xcodegen generate` tiếp theo.

## Lưu ý

- App Group `group.com.tuanid.quaytaphoa.app` phải bật ở cả target app và
  widget, cùng một Team, thì widget mới đọc được dữ liệu doanh thu
  (xem `docs/widget-testing.md`).
- CI trên GitHub build cho simulator nên không cần Team ID; biến môi trường
  để trống trên CI là bình thường.
