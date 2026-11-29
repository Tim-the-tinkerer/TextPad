import Foundation

struct TextEncoding: Hashable {
    let encoding: String.Encoding
    let name: String

    init(encoding: String.Encoding, name: String) {
        self.encoding = encoding
        self.name = name
    }

    static let supported: [TextEncoding] = [
        TextEncoding(encoding: .utf8, name: "UTF-8"),
        TextEncoding(encoding: .utf16LittleEndian, name: "UTF-16 LE"),
        TextEncoding(encoding: .utf16BigEndian, name: "UTF-16 BE"),
        TextEncoding(encoding: .ascii, name: "ASCII"),
        TextEncoding(encoding: .isoLatin1, name: "ISO Latin-1"),
        TextEncoding(encoding: .windowsCP1252, name: "Windows Latin-1"),
        TextEncoding(encoding: .macOSRoman, name: "Mac Roman")
    ]

    static func named(_ encoding: String.Encoding) -> String {
        if let match = supported.first(where: { $0.encoding == encoding }) {
            return match.name
        }
        if encoding == .utf16 {
            return "UTF-16"
        }
        return "Unknown"
    }

    static func from(encoding: String.Encoding) -> TextEncoding {
        supported.first { $0.encoding == encoding } ?? TextEncoding(encoding: encoding, name: named(encoding))
    }
}

enum LineEnding: String, CaseIterable {
    case lf = "LF"
    case crlf = "CRLF"
    case cr = "CR"
    case mixed = "Mixed"

    var displayName: String { rawValue }

    var separator: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        case .mixed: return "\n"
        }
    }

    static func detect(in text: String) -> LineEnding {
        var hasLF = false
        var hasCR = false
        var hasCRLF = false

        // Swift treats CR+LF as one Character, so walk scalars or a CRLF file looks empty of newlines.
        let scalars = text.unicodeScalars
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let value = scalars[index].value
            if value == 13 {
                let next = scalars.index(after: index)
                if next < scalars.endIndex, scalars[next].value == 10 {
                    hasCRLF = true
                    index = scalars.index(after: next)
                    continue
                }
                hasCR = true
            } else if value == 10 {
                hasLF = true
            }
            index = scalars.index(after: index)
        }

        if hasCRLF && (hasCR || hasLF) { return .mixed }
        if hasCRLF { return .crlf }
        if hasCR && hasLF { return .mixed }
        if hasCR { return .cr }
        if hasLF { return .lf }
        return .lf
    }

    /// 1-based line number at a UTF-16 offset. CR, LF, and CRLF each end one line.
    static func lineNumber(at location: Int, in text: NSString) -> Int {
        let end = min(max(location, 0), text.length)
        guard end > 0 else { return 1 }
        var line = 1
        var index = 0
        while index < end {
            let codeUnit = text.character(at: index)
            if codeUnit == 0x0A {
                line += 1
            } else if codeUnit == 0x0D {
                let next = index + 1
                if next >= end || text.character(at: next) != 0x0A {
                    line += 1
                }
            }
            index += 1
        }
        return line
    }

    /// The text view reports this before the edit, while `text` is still the old contents.
    /// A normal character does not change the detected ending. A break does, and so does
    /// an edit that splits or joins a CR+LF pair without itself containing a break.
    static func editMayAffectLineEndings(in text: NSString, replacedRange: NSRange, replacement: String) -> Bool {
        guard replacedRange.location != NSNotFound else { return false }
        let length = text.length
        let location = max(0, min(replacedRange.location, length))
        let removedLength = max(0, min(replacedRange.length, length - location))

        if removedLength > 0 {
            let removed = text.substring(with: NSRange(location: location, length: removedLength))
            if removed.rangeOfCharacter(from: .newlines) != nil { return true }
        }
        if replacement.rangeOfCharacter(from: .newlines) != nil { return true }

        let before: unichar = location > 0 ? text.character(at: location - 1) : 0
        let afterIndex = location + removedLength
        let after: unichar = afterIndex < length ? text.character(at: afterIndex) : 0
        return before == 0x0D && after == 0x0A
    }

    static func normalize(_ text: String, to ending: LineEnding) -> String {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        switch ending {
        case .lf, .mixed:
            return unified
        case .crlf:
            return unified.replacingOccurrences(of: "\n", with: "\r\n")
        case .cr:
            return unified.replacingOccurrences(of: "\n", with: "\r")
        }
    }
}

enum LineEndingPolicy: String, CaseIterable {
    case preserve
    case lf
    case crlf

    var displayName: String {
        switch self {
        case .preserve: return "Preserve"
        case .lf: return "Unix (LF)"
        case .crlf: return "Windows (CRLF)"
        }
    }

    func apply(to text: String, original: LineEnding) -> String {
        switch self {
        case .preserve:
            return text
        case .lf:
            return LineEnding.normalize(text, to: .lf)
        case .crlf:
            return LineEnding.normalize(text, to: .crlf)
        }
    }

    func resultingEnding(original: LineEnding) -> LineEnding {
        switch self {
        case .preserve: return original
        case .lf: return .lf
        case .crlf: return .crlf
        }
    }
}

enum DocumentEncodingSupport {
    static func hasBOM(_ data: Data, for encoding: String.Encoding) -> Bool {
        if encoding == .utf8 {
            return data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF
        }
        if encoding == .utf16LittleEndian {
            return data.count >= 2 && data[0] == 0xFF && data[1] == 0xFE
        }
        if encoding == .utf16BigEndian {
            return data.count >= 2 && data[0] == 0xFE && data[1] == 0xFF
        }
        return false
    }

    static func detectEncoding(in data: Data) -> String.Encoding? {
        if data.isEmpty { return .utf8 }

        if data.count >= 3, data[0] == 0xEF, data[1] == 0xBB, data[2] == 0xBF {
            return .utf8
        }
        if data.count >= 2, data[0] == 0xFF, data[1] == 0xFE {
            return .utf16LittleEndian
        }
        if data.count >= 2, data[0] == 0xFE, data[1] == 0xFF {
            return .utf16BigEndian
        }

        if let utf16 = detectUTF16Endianness(in: data) {
            return utf16
        }

        if let text = String(data: data, encoding: .utf8), isReasonableUTF8(text, data: data) {
            return .utf8
        }

        if data.allSatisfy({ $0 < 0x80 }) {
            return .ascii
        }

        for encoding in [String.Encoding.windowsCP1252, .isoLatin1, .macOSRoman] {
            if let text = String(data: data, encoding: encoding), isPlausibleSingleByteText(text) {
                return encoding
            }
        }

        // Match Windows behavior: open undecodable bytes as ISO Latin-1 rather than failing.
        return .isoLatin1
    }

    static func stripBOM(from data: Data, encoding: String.Encoding) -> Data {
        if encoding == .utf8, data.count >= 3, data[0] == 0xEF, data[1] == 0xBB, data[2] == 0xBF {
            return data.dropFirst(3)
        }
        if data.count >= 2, data[0] == 0xFF, data[1] == 0xFE,
           encoding == .utf16LittleEndian || encoding == .utf16 {
            return data.dropFirst(2)
        }
        if data.count >= 2, data[0] == 0xFE, data[1] == 0xFF,
           encoding == .utf16BigEndian || encoding == .utf16 {
            return data.dropFirst(2)
        }
        return data
    }

    static func decode(_ data: Data, encoding: String.Encoding) -> String? {
        let resolved = resolveUTF16Encoding(encoding, in: data)
        let payload = stripBOM(from: data, encoding: resolved)
        return String(data: payload, encoding: resolved)
    }

    static func encode(_ text: String, encoding: String.Encoding, lineEndingPolicy: LineEndingPolicy, originalLineEnding: LineEnding, includeBOM: Bool) -> Data? {
        let normalized = lineEndingPolicy.apply(to: text, original: originalLineEnding)
        guard var payload = normalized.data(using: encoding, allowLossyConversion: false) else { return nil }
        if includeBOM, let bom = bom(for: encoding) {
            payload = bom + payload
        }
        return payload
    }

    private static func bom(for encoding: String.Encoding) -> Data? {
        switch encoding {
        case .utf8:
            return Data([0xEF, 0xBB, 0xBF])
        case .utf16LittleEndian:
            return Data([0xFF, 0xFE])
        case .utf16BigEndian:
            return Data([0xFE, 0xFF])
        default:
            return nil
        }
    }

    private static func resolveUTF16Encoding(_ encoding: String.Encoding, in data: Data) -> String.Encoding {
        switch encoding {
        case .utf16LittleEndian, .utf16BigEndian:
            return encoding
        case .utf16:
            if data.count >= 2, data[0] == 0xFF, data[1] == 0xFE { return .utf16LittleEndian }
            if data.count >= 2, data[0] == 0xFE, data[1] == 0xFF { return .utf16BigEndian }
            return detectUTF16Endianness(in: data) ?? .utf16BigEndian
        default:
            return encoding
        }
    }

    private static func detectUTF16Endianness(in data: Data) -> String.Encoding? {
        guard data.count >= 4, data.count % 2 == 0 else { return nil }

        var zeroEven = 0
        var zeroOdd = 0
        let pairs = min(data.count / 2, 32 * 1024)
        for index in 0..<pairs {
            let even = data[index * 2]
            let odd = data[index * 2 + 1]
            if even == 0 && odd != 0 { zeroEven += 1 }
            if odd == 0 && even != 0 { zeroOdd += 1 }
        }

        let candidates: [String.Encoding]
        if zeroEven > zeroOdd * 2 {
            candidates = [.utf16BigEndian, .utf16LittleEndian]
        } else if zeroOdd > zeroEven * 2 {
            candidates = [.utf16LittleEndian, .utf16BigEndian]
        } else {
            return nil
        }

        guard max(zeroEven, zeroOdd) > max(2, pairs / 8) else { return nil }

        for encoding in candidates {
            if let text = String(data: data, encoding: encoding), isReasonableUTF16(text) {
                return encoding
            }
        }
        return nil
    }

    private static func isReasonableUTF8(_ text: String, data: Data) -> Bool {
        guard !text.isEmpty else { return true }
        if text.contains("\u{FFFD}") {
            return data.isEmpty
        }
        return true
    }

    private static func isReasonableUTF16(_ text: String) -> Bool {
        guard !text.isEmpty else { return true }
        if text.contains("\u{FFFD}") { return false }

        var suspicious = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x00...0x08, 0x0B, 0x0C, 0x0E...0x1F:
                suspicious += 2
            case 0x80...0x9F:
                suspicious += 1
            default:
                break
            }
        }
        return suspicious <= max(2, text.count / 100)
    }

    private static func isPlausibleSingleByteText(_ text: String) -> Bool {
        guard !text.isEmpty else { return true }
        if text.contains("\u{FFFD}") { return false }

        var suspicious = 0
        var meaningful = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x09, 0x0A, 0x0D, 0x20...0x7E, 0xA0...0xFF:
                meaningful += 1
            case 0x00...0x08, 0x0B, 0x0C, 0x0E...0x1F:
                suspicious += 2
            case 0x80...0x9F:
                suspicious += 1
            default:
                meaningful += 1
            }
        }

        let total = meaningful + suspicious
        guard total > 0 else { return true }
        return Double(suspicious) / Double(total) < 0.05
    }
}
