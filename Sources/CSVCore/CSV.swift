import Foundation

// MARK: - File format details that are preserved on save

public enum CSVLineEnding: String, CaseIterable, Sendable {
    case lf, crlf, cr

    public var characters: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }

    public var displayName: String {
        switch self {
        case .lf: return "LF (macOS / Linux)"
        case .crlf: return "CRLF (Windows)"
        case .cr: return "CR (Classic Mac)"
        }
    }

    public var shortName: String {
        switch self {
        case .lf: return "LF"
        case .crlf: return "CRLF"
        case .cr: return "CR"
        }
    }
}

public enum CSVTextEncoding: String, CaseIterable, Sendable {
    case utf8, utf8BOM, utf16, shiftJIS, windowsLatin1

    public var displayName: String {
        switch self {
        case .utf8: return "UTF-8"
        case .utf8BOM: return "UTF-8 with BOM (Excel)"
        case .utf16: return "UTF-16"
        case .shiftJIS: return "Shift_JIS (Windows-31J)"
        case .windowsLatin1: return "Western (Windows-1252)"
        }
    }

    public var stringEncoding: String.Encoding {
        switch self {
        case .utf8, .utf8BOM: return .utf8
        case .utf16: return .utf16
        case .shiftJIS:
            // CP932 / Windows-31J: what Excel on Japanese Windows writes.
            let cf = CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        case .windowsLatin1: return .windowsCP1252
        }
    }
}

public struct CSVFormat: Equatable, Sendable {
    public var encoding: CSVTextEncoding
    public var lineEnding: CSVLineEnding
    public var endsWithNewline: Bool

    public init(encoding: CSVTextEncoding = .utf8, lineEnding: CSVLineEnding = .lf, endsWithNewline: Bool = true) {
        self.encoding = encoding
        self.lineEnding = lineEnding
        self.endsWithNewline = endsWithNewline
    }
}

public enum CSVError: LocalizedError, Equatable {
    case undecodable
    case unencodable(CSVTextEncoding)

    public var errorDescription: String? {
        switch self {
        case .undecodable:
            return "The file's text encoding could not be recognized."
        case .unencodable(let encoding):
            return "Some characters can't be saved as \(encoding.displayName)."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .undecodable:
            return "Supported encodings are UTF-8, UTF-16, Shift_JIS and Windows-1252."
        case .unencodable:
            return "Choose Format > Text Encoding > UTF-8, then save again."
        }
    }
}

// MARK: - Reading and writing files

public enum CSVFile {
    /// Decodes file bytes, detecting the text encoding, line ending and trailing newline.
    public static func decode(_ data: Data) throws -> (rows: [[String]], format: CSVFormat) {
        var format = CSVFormat()
        let text: String

        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            guard let s = String(data: data.dropFirst(3), encoding: .utf8) else { throw CSVError.undecodable }
            format.encoding = .utf8BOM
            text = s
        } else if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard let s = String(data: data, encoding: .utf16) else { throw CSVError.undecodable }
            format.encoding = .utf16
            text = s
        } else if let s = String(data: data, encoding: .utf8) {
            format.encoding = .utf8
            text = s
        } else if let s = String(data: data, encoding: CSVTextEncoding.shiftJIS.stringEncoding) {
            format.encoding = .shiftJIS
            text = s
        } else if let s = String(data: data, encoding: .windowsCP1252) {
            format.encoding = .windowsLatin1
            text = s
        } else {
            throw CSVError.undecodable
        }

        format.lineEnding = detectLineEnding(text)
        if let last = text.utf8.last {
            format.endsWithNewline = (last == 10 || last == 13)
        }
        return (CSV.parse(text), format)
    }

    public static func encode(_ rows: [[String]], format: CSVFormat) throws -> Data {
        let text = CSV.serialize(rows, lineEnding: format.lineEnding.characters, endsWithNewline: format.endsWithNewline)
        switch format.encoding {
        case .utf8:
            return Data(text.utf8)
        case .utf8BOM:
            return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
        default:
            guard let data = text.data(using: format.encoding.stringEncoding, allowLossyConversion: false) else {
                throw CSVError.unencodable(format.encoding)
            }
            return data
        }
    }

    static func detectLineEnding(_ text: String) -> CSVLineEnding {
        var previousWasCR = false
        for byte in text.utf8 {
            if previousWasCR { return byte == 10 ? .crlf : .cr }
            if byte == 13 { previousWasCR = true } else if byte == 10 { return .lf }
        }
        return previousWasCR ? .cr : .lf
    }
}

// MARK: - RFC 4180 parsing and serialization

public enum CSV {
    /// Parses delimited text into rows. Quoted fields may contain delimiters, quotes ("") and line breaks.
    /// The parser is lenient: a stray quote inside an unquoted field is kept as a literal character.
    public static func parse(_ text: String, delimiter: UInt8 = UInt8(ascii: ",")) -> [[String]] {
        let quote = UInt8(ascii: "\"")
        let cr: UInt8 = 13, lf: UInt8 = 10

        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var inQuotes = false
        var rowPending = false  // true once anything belonging to the current row was read

        let utf8 = Array(text.utf8)
        utf8.withUnsafeBufferPointer { bytes in
            let n = bytes.count
            var i = 0
            while i < n {
                let b = bytes[i]
                if inQuotes {
                    if b == quote {
                        if i + 1 < n && bytes[i + 1] == quote {
                            field.append(quote)
                            i += 2
                            continue
                        }
                        inQuotes = false
                    } else {
                        field.append(b)
                    }
                    i += 1
                    continue
                }
                switch b {
                case quote:
                    rowPending = true
                    if field.isEmpty { inQuotes = true } else { field.append(b) }
                    i += 1
                case delimiter:
                    rowPending = true
                    row.append(String(decoding: field, as: UTF8.self))
                    field.removeAll(keepingCapacity: true)
                    i += 1
                case cr, lf:
                    row.append(String(decoding: field, as: UTF8.self))
                    field.removeAll(keepingCapacity: true)
                    rows.append(row)
                    row = []
                    rowPending = false
                    i += (b == cr && i + 1 < n && bytes[i + 1] == lf) ? 2 : 1
                default:
                    rowPending = true
                    field.append(b)
                    i += 1
                }
            }
        }
        if rowPending || !field.isEmpty {
            row.append(String(decoding: field, as: UTF8.self))
            rows.append(row)
        }
        return rows
    }

    public static func serialize(_ rows: [[String]], delimiter: Character = ",", lineEnding: String = "\n", endsWithNewline: Bool = true) -> String {
        var out = rows
            .map { $0.map { escape($0, delimiter: delimiter) }.joined(separator: String(delimiter)) }
            .joined(separator: lineEnding)
        if endsWithNewline && !rows.isEmpty { out += lineEnding }
        return out
    }

    public static func escape(_ field: String, delimiter: Character = ",") -> String {
        let d = delimiter.unicodeScalars.first!
        let needsQuotes = field.unicodeScalars.contains { $0 == "\"" || $0 == d || $0 == "\n" || $0 == "\r" }
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
