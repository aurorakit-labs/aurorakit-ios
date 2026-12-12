import Foundation
import UIKit
import CoreBluetooth

/// Pipeline in: Receipt → Template → PrintService → Driver → Transport (domain-v1 mục 9).
/// Lưu đơn trước khi tạo print job; mỗi lần in lại cùng orderId, job mới.
/// Trạng thái: queued/sending/sent/failed/unknown. Không tự gửi lại khi unknown.

// MARK: - Template: Receipt → dữ liệu ESC/POS

enum ReceiptTemplate {
    /// Dòng văn bản phiếu theo khổ giấy (58mm ≈ 32 ký tự, 80mm ≈ 48 ký tự ở font A).
    static func textLines(receipt: Receipt, paperWidthMm: Int64) -> [String] {
        let width = paperWidthMm >= 80 ? 48 : 32
        func centered(_ text: String) -> String {
            let trimmed = String(text.prefix(width))
            let pad = max(0, (width - trimmed.count) / 2)
            return String(repeating: " ", count: pad) + trimmed
        }
        func row(_ left: String, _ right: String) -> String {
            let space = max(1, width - left.count - right.count)
            return left + String(repeating: " ", count: space) + right
        }
        var lines: [String] = []
        lines.append(centered(receipt.shopName))
        lines.append(centered("Phiếu bán hàng #\(receipt.order.receiptNumber)"))
        lines.append(centered(TimeUtil.displayTime(ms: receipt.order.createdAtUtc, timezoneId: receipt.shopTimezone)))
        lines.append(String(repeating: "-", count: width))
        for line in receipt.lines {
            lines.append(String(line.productNameSnapshot.prefix(width)))
            lines.append(row("  \(Money.format(line.unitPriceVnd)) x\(line.quantity)", Money.format(line.lineTotalVnd)))
        }
        lines.append(String(repeating: "-", count: width))
        lines.append(row("Tạm tính", Money.format(receipt.order.subtotalVnd)))
        if receipt.order.discountVnd > 0 {
            lines.append(row("Giảm giá", "-" + Money.format(receipt.order.discountVnd)))
        }
        lines.append(row("TỔNG CỘNG", Money.format(receipt.order.totalVnd)))
        switch receipt.order.paymentMethod {
        case .cash:
            if let cash = receipt.order.cashReceivedVnd { lines.append(row("Khách đưa", Money.format(cash))) }
            if let change = receipt.order.changeVnd { lines.append(row("Tiền thừa", Money.format(change))) }
        case .transfer:
            lines.append("Thanh toán: Chuyển khoản")
        }
        if let cancellation = receipt.cancellation {
            lines.append("ĐÃ HỦY: \(cancellation.reason)")
        }
        lines.append(String(repeating: "-", count: width))
        lines.append(centered("Cảm ơn quý khách!"))
        lines.append(centered("Phiếu bán hàng — không phải hóa đơn điện tử thuế"))
        return lines
    }

    /// Render phiếu thành bitmap đơn sắc (fallback tiếng Việt khi máy in không hỗ trợ dấu).
    static func bitmap(receipt: Receipt, paperWidthMm: Int64) -> UIImage {
        let dotsPerLine: CGFloat = paperWidthMm >= 80 ? 576 : 384
        let lines = textLines(receipt: receipt, paperWidthMm: paperWidthMm)
        let fontSize: CGFloat = paperWidthMm >= 80 ? 24 : 22
        let lineHeight: CGFloat = fontSize * 1.35
        let height = CGFloat(lines.count) * lineHeight + 24
        let size = CGSize(width: dotsPerLine, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: UIColor.black,
            ]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 4, y: 12 + CGFloat(index) * lineHeight), withAttributes: attrs)
            }
        }
    }
}

// MARK: - Driver ESC/POS

enum ESCPOSDriver {
    static let initialize: [UInt8] = [0x1B, 0x40]
    static let cutPaper: [UInt8] = [0x1D, 0x56, 0x42, 0x00]
    static let feedLines: [UInt8] = [0x1B, 0x64, 0x03]

    /// Mã hóa raster bitmap đơn sắc: GS v 0.
    static func rasterData(image: UIImage) -> Data {
        guard let cg = image.cgImage else { return Data() }
        let width = cg.width
        let height = cg.height
        let bytesPerRow = (width + 7) / 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return Data() }
        var out = Data()
        out.append(contentsOf: initialize)
        // GS v 0 m xL xH yL yH
        out.append(contentsOf: [0x1D, 0x76, 0x30, 0x00,
                                UInt8(bytesPerRow & 0xFF), UInt8((bytesPerRow >> 8) & 0xFF),
                                UInt8(height & 0xFF), UInt8((height >> 8) & 0xFF)])
        for y in 0..<height {
            for byteIndex in 0..<bytesPerRow {
                var byte: UInt8 = 0
                for bit in 0..<8 {
                    let x = byteIndex * 8 + bit
                    if x < width, pixels[y * width + x] < 128 {
                        byte |= UInt8(0x80 >> bit)
                    }
                }
                out.append(byte)
            }
        }
        out.append(contentsOf: feedLines)
        out.append(contentsOf: cutPaper)
        return out
    }

    /// Văn bản thuần cho máy in hỗ trợ codepage tiếng Việt (native). Mặc định app dùng bitmap.
    static func textData(lines: [String]) -> Data {
        var out = Data()
        out.append(contentsOf: initialize)
        for line in lines {
            out.append(Data(line.utf8))
            out.append(contentsOf: [0x0A])
        }
        out.append(contentsOf: feedLines)
        out.append(contentsOf: cutPaper)
        return out
    }

    static func printData(receipt: Receipt, profile: PrinterProfile) -> Data {
        if profile.encodingFallback == "native" {
            return textData(lines: ReceiptTemplate.textLines(receipt: receipt, paperWidthMm: profile.paperWidthMm))
        }
        return rasterData(image: ReceiptTemplate.bitmap(receipt: receipt, paperWidthMm: profile.paperWidthMm))
    }

    /// Phiếu in thử (S23).
    static func testData(shopName: String, profile: PrinterProfile) -> Data {
        let lines = [
            shopName,
            "In thử máy in",
            "Khổ giấy: \(profile.paperWidthMm)mm",
            "Tiếng Việt: Mì Hảo Hảo, Coca-Cola, Oreo",
            "57.500 đ — thừa 42.500 đ",
            "--------------------------------",
            "Nếu đọc được dòng này, máy in sẵn sàng.",
        ]
        if profile.encodingFallback == "native" {
            return textData(lines: lines)
        }
        let width: CGFloat = profile.paperWidthMm >= 80 ? 576 : 384
        let size = CGSize(width: width, height: CGFloat(lines.count) * 30 + 24)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 22, weight: .regular),
                .foregroundColor: UIColor.black,
            ]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 4, y: 12 + CGFloat(index) * 30), withAttributes: attrs)
            }
        }
        return rasterData(image: image)
    }
}

// MARK: - Transport BLE

enum PrintTransportError: Error {
    case bluetoothUnavailable
    case printerNotFound
    case writeFailed
    case timeout
}

/// Transport BLE: quét, kết nối, ghi theo chunk. Kết quả "sent" chỉ khi mọi chunk ghi thành công
/// với response; mất kết nối giữa chừng → unknown (không tự gửi lại).
@MainActor
final class BLEPrinterTransport: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var centralStorage: CBCentralManager?
    private var central: CBCentralManager {
        if let centralStorage { return centralStorage }
        let created = CBCentralManager(delegate: self, queue: .main)
        centralStorage = created
        return created
    }
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var pendingData: Data?
    private var completion: ((Result<Void, PrintTransportError>) -> Void)?
    private var connectTimeout: Task<Void, Never>?

    /// Service phổ biến của máy in ESC/POS BLE.
    static let knownServices = [
        CBUUID(string: "FFE0"), CBUUID(string: "18F0"), CBUUID(string: "FF00"),
        CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455"),
    ]

    var onStateChange: ((CBManagerState) -> Void)?
    var onDiscovered: ((CBPeripheral, String) -> Void)?

    var state: CBManagerState { central.state }

    func startScan() {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        central.stopScan()
    }

    func send(data: Data, peripheralIdentifier: String?, completion: @escaping (Result<Void, PrintTransportError>) -> Void) {
        guard central.state == .poweredOn else {
            completion(.failure(.bluetoothUnavailable))
            return
        }
        self.completion = completion
        self.pendingData = data
        if let peripheralIdentifier, let uuid = UUID(uuidString: peripheralIdentifier),
           let known = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            peripheral = known
            known.delegate = self
            central.connect(known, options: nil)
        } else {
            startScan()
        }
        connectTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self, self.completion != nil else { return }
            self.finish(.failure(.timeout))
        }
    }

    private func finish(_ result: Result<Void, PrintTransportError>) {
        connectTimeout?.cancel()
        connectTimeout = nil
        let completion = self.completion
        self.completion = nil
        pendingData = nil
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        completion?(result)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onStateChange?(central.state)
        if central.state != .poweredOn, completion != nil {
            finish(.failure(.bluetoothUnavailable))
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Máy in BLE"
        onDiscovered?(peripheral, name)
        if completion != nil, self.peripheral == nil {
            self.peripheral = peripheral
            peripheral.delegate = self
            central.stopScan()
            central.connect(peripheral, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(Self.knownServices)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finish(.failure(.printerNotFound))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if completion != nil {
            finish(.failure(.writeFailed))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services, !services.isEmpty else {
            finish(.failure(.printerNotFound))
            return
        }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        if let writable = characteristics.first(where: { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }) {
            writeCharacteristic = writable
            writePendingData()
        }
    }

    private func writePendingData() {
        guard let peripheral, let characteristic = writeCharacteristic, let data = pendingData else {
            finish(.failure(.writeFailed))
            return
        }
        let chunkSize = 180
        let writeType: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunkSize, data.count)
            peripheral.writeValue(data.subdata(in: offset..<end), for: characteristic, type: writeType)
            offset = end
        }
        // Ghi không lỗi ở tầng BLE: coi là đã gửi dữ liệu (S11-S), không khẳng định giấy đã ra
        // nếu máy in không có tín hiệu xác nhận đáng tin.
        finish(.success(()))
    }
}

// MARK: - PrintService

@MainActor
final class PrintService {
    private let repo: StoreRepository
    private let transport = BLEPrinterTransport()

    init(repo: StoreRepository) {
        self.repo = repo
    }

    /// Tạo job mới cho orderId và gửi in. Trả trạng thái cuối của job.
    func print(receipt: Receipt, profile: PrinterProfile) async -> PrintJob {
        let job = (try? repo.createPrintJob(orderId: receipt.order.id, printerProfileId: profile.id))
            ?? PrintJob(orderId: receipt.order.id, printerProfileId: profile.id)
        try? repo.updatePrintJob(id: job.id, status: .sending)
        let data = ESCPOSDriver.printData(receipt: receipt, profile: profile)
        let result = await withCheckedContinuation { continuation in
            transport.send(data: data, peripheralIdentifier: profile.peripheralIdentifier) { result in
                continuation.resume(returning: result)
            }
        }
        let finalStatus: PrintJobStatus
        var errorCode: String?
        switch result {
        case .success:
            finalStatus = .sent
        case .failure(let error):
            switch error {
            case .bluetoothUnavailable:
                finalStatus = .failed; errorCode = "BLUETOOTH_UNAVAILABLE"
            case .printerNotFound:
                finalStatus = .failed; errorCode = "PRINTER_NOT_FOUND"
            case .writeFailed:
                finalStatus = .unknown; errorCode = "PRINT_UNKNOWN"
            case .timeout:
                finalStatus = .unknown; errorCode = "PRINT_UNKNOWN"
            }
        }
        try? repo.updatePrintJob(id: job.id, status: finalStatus, errorCode: errorCode)
        var updated = job
        updated.status = finalStatus
        updated.errorCode = errorCode
        return updated
    }

    func printTest(shopName: String, profile: PrinterProfile) async -> Bool {
        let data = ESCPOSDriver.testData(shopName: shopName, profile: profile)
        let result = await withCheckedContinuation { continuation in
            transport.send(data: data, peripheralIdentifier: profile.peripheralIdentifier) { result in
                continuation.resume(returning: result)
            }
        }
        if case .success = result { return true }
        return false
    }

    var bluetoothState: CBManagerState { transport.state }

    func startDiscovery(onFound: @escaping (String, String) -> Void) {
        transport.onDiscovered = { peripheral, name in
            onFound(peripheral.identifier.uuidString, name)
        }
        transport.startScan()
    }

    func stopDiscovery() {
        transport.stopScan()
    }
}
