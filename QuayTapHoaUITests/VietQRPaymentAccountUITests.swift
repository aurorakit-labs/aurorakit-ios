import XCTest

/// UI test hồi quy: nút "Thêm tài khoản nhận tiền" ở màn Thanh toán VietQR
/// phải mở form (lỗi 14/12: chạm nút không mở form, không log — hai modifier
/// .sheet trên cùng một view khiến sheet tạo tài khoản không trình bày được).
final class VietQRPaymentAccountUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func waitTap(_ element: XCUIElement, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Không thấy phần tử: \(element)", file: file, line: line)
        element.tap()
    }

    /// Cuộn form tới khi phần tử xuất hiện và chạm được (hàng dưới màn hình/bàn phím
    /// trong Form chưa được dựng cho tới khi cuộn tới).
    private func scrollTap(_ app: XCUIApplication, _ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Không thấy phần tử sau khi cuộn: \(element)", file: file, line: line)
        element.tap()
    }

    private func createShopIfNeeded(_ app: XCUIApplication) {
        let createButton = app.buttons["Tạo cửa hàng"].firstMatch
        guard createButton.waitForExistence(timeout: 5) else { return }
        createButton.tap()
        let nameField = app.textFields["Ví dụ: Tạp hóa Minh Anh"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Tạp hóa Kiểm Thử")
        app.buttons["Tạo cửa hàng"].firstMatch.tap()
        // Popup xác nhận tạo cửa hàng thành công.
        let startButton = app.buttons["Bắt đầu bán hàng"]
        if startButton.waitForExistence(timeout: 5) { startButton.tap() }
        XCTAssertTrue(app.tabBars.buttons["Cài đặt"].waitForExistence(timeout: 10))
    }

    private func openVietQRSettings(_ app: XCUIApplication) {
        waitTap(app.tabBars.buttons["Cài đặt"])
        waitTap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Thanh toán VietQR")).firstMatch)
        XCTAssertTrue(app.navigationBars["Thanh toán VietQR"].waitForExistence(timeout: 5))
    }

    private func pickBank(_ app: XCUIApplication, search: String, labelContains: String) {
        waitTap(app.buttons["bankPickerButton"])
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText(search)
        waitTap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", labelContains)).firstMatch)
        XCTAssertTrue(app.buttons["bankPickerButton"].waitForExistence(timeout: 5))
    }

    private func fillAndSave(_ app: XCUIApplication, accountNumber: String, accountName: String, makeActive: Bool) {
        let numberField = app.textFields["accountNumberField"]
        waitTap(numberField)
        numberField.typeText(accountNumber)
        let nameField = app.textFields["accountNameField"]
        waitTap(nameField)
        nameField.typeText(accountName)
        if makeActive {
            let toggle = app.switches["makeActiveToggle"]
            var swipes = 0
            while !(toggle.exists && toggle.isHittable) && swipes < 8 {
                app.swipeUp()
                swipes += 1
            }
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            if (toggle.value as? String) != "1" {
                // Chạm đúng phần công tắc ở mép phải hàng (chạm giữa hàng trúng nhãn, không đổi trạng thái).
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            }
            XCTAssertEqual(toggle.value as? String, "1", "Toggle Đang dùng chưa bật sau khi chạm")
        }
        scrollTap(app, app.buttons["savePaymentAccountButton"])
    }

    func testAddPaymentAccountOpensFormSavesAndSwitchesActive() throws {
        let app = XCUIApplication()
        app.launch()
        createShopIfNeeded(app)
        openVietQRSettings(app)

        // 1) Chạm "Thêm tài khoản nhận tiền" phải mở form (điểm hồi quy chính).
        waitTap(app.buttons["addPaymentAccountButton"])
        XCTAssertTrue(app.buttons["bankPickerButton"].waitForExistence(timeout: 5),
                      "Chạm Thêm tài khoản nhận tiền không mở form")

        // 2) Chọn Techcombank, lưu với số tài khoản có số 0 đầu.
        pickBank(app, search: "Techcombank", labelContains: "Techcombank")
        fillAndSave(app, accountNumber: "0123456789", accountName: "NGUYEN VAN A", makeActive: false)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Techcombank")).firstMatch
            .waitForExistence(timeout: 5), "Tài khoản Techcombank chưa hiện sau khi lưu")
        XCTAssertTrue(app.staticTexts["Đang dùng"].waitForExistence(timeout: 5),
                      "Tài khoản đầu tiên phải tự thành Đang dùng")

        // 3) Thêm MB Bank và đổi sang dùng MB.
        waitTap(app.buttons["addPaymentAccountButton"])
        XCTAssertTrue(app.buttons["bankPickerButton"].waitForExistence(timeout: 5))
        pickBank(app, search: "MB", labelContains: "MB Bank")
        fillAndSave(app, accountNumber: "9876543210", accountName: "NGUYEN VAN A", makeActive: true)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "MB Bank")).firstMatch
            .waitForExistence(timeout: 5), "Tài khoản MB Bank chưa hiện sau khi lưu")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "MB Bank", "Đang dùng")).firstMatch
            .waitForExistence(timeout: 5), "Hàng MB Bank chưa có nhãn Đang dùng sau khi lưu")

        // Mở lại MB: phải là tài khoản đang dùng (toggle bị khóa + ghi chú đang dùng).
        waitTap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "MB Bank")).firstMatch)
        let activeNote = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Đây là tài khoản đang dùng")).firstMatch
        var swipes = 0
        while !activeNote.exists && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(activeNote.waitForExistence(timeout: 5), "MB Bank chưa trở thành tài khoản đang dùng")
        let activeToggle = app.switches["makeActiveToggle"]
        XCTAssertTrue(activeToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(activeToggle.value as? String, "1", "Toggle Đang dùng của MB Bank phải bật")
        app.buttons["Hủy"].firstMatch.tap()

        // 4) Thoát/mở lại app: cấu hình được giữ nguyên.
        app.terminate()
        app.launch()
        openVietQRSettings(app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Techcombank")).firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "MB Bank")).firstMatch
            .waitForExistence(timeout: 5))
    }
}
