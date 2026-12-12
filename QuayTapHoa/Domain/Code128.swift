import Foundation

/// Encoder Code 128 thuần Swift (bộ mã B/C, checksum mod 103).
/// Dùng cho tem sản phẩm (domain-v1 mục 9). Có unit test đi kèm.
public enum Code128 {

    /// Bảng độ rộng vạch/khoảng cho giá trị 0...106 (mỗi chuỗi 6 số, stop 7 số).
    static let patterns: [String] = [
        "212222","222122","222221","121223","121322","131222","122213","122312","132212","221213",
        "221312","231212","112232","122132","122231","113222","123122","123221","223211","221132",
        "221231","213212","223112","312131","311222","321122","321221","312212","322112","322211",
        "212123","212321","232121","111323","131123","131321","112313","132113","132311","211313",
        "231113","231311","112133","112331","132131","113123","113321","133121","313121","211331",
        "231131","213113","213311","213131","311123","311321","331121","312113","312311","332111",
        "314111","221411","431111","111224","111422","121124","121421","141122","141221","112214",
        "112412","122114","122411","142112","142211","241211","221114","413111","241112","134111",
        "111242","121142","121241","114212","124112","124211","411212","421112","421211","212141",
        "214121","412121","111143","111341","131141","114113","114311","411113","411311","113141",
        "114131","311141","411131","211412","211214","211232","2331112"
    ]

    public enum Code128Error: Error, Equatable {
        case emptyInput
        case unsupportedCharacter(Character)
    }

    /// Mã hóa chuỗi thành dãy giá trị Code 128 gồm start, dữ liệu, checksum, stop.
    public static func encode(_ input: String) throws -> [Int] {
        guard !input.isEmpty else { throw Code128Error.emptyInput }
        let chars = Array(input)
        for ch in chars {
            guard let v = ch.asciiValue, v >= 32, v <= 126 else {
                throw Code128Error.unsupportedCharacter(ch)
            }
        }
        func isDigit(_ ch: Character) -> Bool { ch >= "0" && ch <= "9" }
        func digitRun(from i: Int) -> Int {
            var n = 0
            while i + n < chars.count, isDigit(chars[i + n]) { n += 1 }
            return n
        }

        var values: [Int] = []
        var inC = false
        let leadingRun = digitRun(from: 0)
        if leadingRun == chars.count {
            // Toàn số: dùng C, số lẻ thì ký tự cuối đi qua B.
            values.append(105) // Start C
            inC = true
        } else if leadingRun >= 4 {
            values.append(105)
            inC = true
        } else {
            values.append(104) // Start B
            inC = false
        }

        var i = 0
        while i < chars.count {
            if inC {
                if i + 1 < chars.count, isDigit(chars[i]), isDigit(chars[i + 1]) {
                    let pair = Int(String(chars[i]))! * 10 + Int(String(chars[i + 1]))!
                    values.append(pair)
                    i += 2
                } else {
                    values.append(100) // Code B
                    inC = false
                }
            } else {
                let run = digitRun(from: i)
                if run >= 4 {
                    if run % 2 == 1 {
                        // Phát một số ở B để phần còn lại chẵn cho C.
                        values.append(Int(chars[i].asciiValue!) - 32)
                        i += 1
                    }
                    values.append(99) // Code C
                    inC = true
                } else {
                    values.append(Int(chars[i].asciiValue!) - 32)
                    i += 1
                }
            }
        }

        var checksum = values[0]
        for (index, value) in values.dropFirst().enumerated() {
            checksum += (index + 1) * value
        }
        values.append(checksum % 103)
        values.append(106) // Stop
        return values
    }

    /// Mở rộng dãy giá trị thành module vạch (true = vạch đen). Chưa gồm vùng yên (quiet zone).
    public static func modules(for values: [Int]) -> [Bool] {
        var result: [Bool] = []
        for value in values {
            guard value >= 0, value < patterns.count else { continue }
            var isBar = true
            for ch in patterns[value] {
                let width = Int(String(ch)) ?? 0
                result.append(contentsOf: Array(repeating: isBar, count: width))
                isBar.toggle()
            }
        }
        return result
    }

    public static func modules(for input: String) throws -> [Bool] {
        modules(for: try encode(input))
    }
}
