import XCTest
@testable import CSVCore

final class CSVParseTests: XCTestCase {
    func testSimpleRows() {
        XCTAssertEqual(CSV.parse("a,b,c\n1,2,3\n"), [["a", "b", "c"], ["1", "2", "3"]])
    }

    func testNoTrailingNewline() {
        XCTAssertEqual(CSV.parse("a,b\n1,2"), [["a", "b"], ["1", "2"]])
    }

    func testEmptyInput() {
        XCTAssertEqual(CSV.parse(""), [])
    }

    func testEmptyFields() {
        XCTAssertEqual(CSV.parse(",,\n"), [["", "", ""]])
        XCTAssertEqual(CSV.parse("a,\n"), [["a", ""]])
    }

    func testBlankLineInMiddle() {
        XCTAssertEqual(CSV.parse("a\n\nb\n"), [["a"], [""], ["b"]])
    }

    func testQuotedFields() {
        let text = "name,note\n\"Smith, John\",\"He said \"\"hi\"\"\"\n\"multi\nline\",x\n"
        XCTAssertEqual(CSV.parse(text), [
            ["name", "note"],
            ["Smith, John", "He said \"hi\""],
            ["multi\nline", "x"],
        ])
    }

    func testQuotedEmptyFieldAtEnd() {
        XCTAssertEqual(CSV.parse("\"\""), [[""]])
        XCTAssertEqual(CSV.parse("a,\"\""), [["a", ""]])
    }

    func testCRLFAndCR() {
        XCTAssertEqual(CSV.parse("a,b\r\nc,d\r\n"), [["a", "b"], ["c", "d"]])
        XCTAssertEqual(CSV.parse("a,b\rc,d"), [["a", "b"], ["c", "d"]])
    }

    func testCRLFInsideQuotesIsKept() {
        XCTAssertEqual(CSV.parse("\"x\r\ny\",z\r\n"), [["x\r\ny", "z"]])
    }

    func testUnicode() {
        XCTAssertEqual(CSV.parse("名前,都市\n田中,東京 🗼\n"), [["名前", "都市"], ["田中", "東京 🗼"]])
    }

    func testStrayQuoteIsLiteral() {
        XCTAssertEqual(CSV.parse("5\"10,x\n"), [["5\"10", "x"]])
    }

    func testTabDelimiter() {
        XCTAssertEqual(CSV.parse("a\tb\n\"c\td\"\te\n", delimiter: 9), [["a", "b"], ["c\td", "e"]])
    }
}

final class CSVSerializeTests: XCTestCase {
    func testEscaping() {
        XCTAssertEqual(CSV.escape("plain"), "plain")
        XCTAssertEqual(CSV.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSV.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSV.escape("x\r\ny"), "\"x\r\ny\"")
    }

    func testRoundTrip() {
        let rows = [["id", "text"], ["1", "a, \"quoted\"\nvalue"], ["2", ""], ["", "日本語"]]
        for ending in ["\n", "\r\n"] {
            let text = CSV.serialize(rows, lineEnding: ending)
            XCTAssertEqual(CSV.parse(text), rows)
        }
    }

    func testTrailingNewlineOption() {
        XCTAssertEqual(CSV.serialize([["a"], ["b"]], endsWithNewline: true), "a\nb\n")
        XCTAssertEqual(CSV.serialize([["a"], ["b"]], endsWithNewline: false), "a\nb")
        XCTAssertEqual(CSV.serialize([], endsWithNewline: true), "")
    }
}

final class CSVFileTests: XCTestCase {
    func testDetectsUTF8AndLF() throws {
        let (rows, format) = try CSVFile.decode(Data("a,b\n1,2\n".utf8))
        XCTAssertEqual(rows, [["a", "b"], ["1", "2"]])
        XCTAssertEqual(format, CSVFormat(encoding: .utf8, lineEnding: .lf, endsWithNewline: true))
    }

    func testDetectsBOMAndCRLFAndNoTrailingNewline() throws {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("名前,年齢\r\n田中,30".utf8)
        let (rows, format) = try CSVFile.decode(data)
        XCTAssertEqual(rows, [["名前", "年齢"], ["田中", "30"]])
        XCTAssertEqual(format, CSVFormat(encoding: .utf8BOM, lineEnding: .crlf, endsWithNewline: false))
        XCTAssertEqual(try CSVFile.encode(rows, format: format), data)
    }

    func testDetectsShiftJIS() throws {
        let text = "名前,都市\r\n田中,東京\r\n"
        let data = text.data(using: CSVTextEncoding.shiftJIS.stringEncoding)!
        let (rows, format) = try CSVFile.decode(data)
        XCTAssertEqual(format.encoding, .shiftJIS)
        XCTAssertEqual(rows, [["名前", "都市"], ["田中", "東京"]])
        XCTAssertEqual(try CSVFile.encode(rows, format: format), data)
    }

    func testUTF16RoundTrip() throws {
        let format = CSVFormat(encoding: .utf16, lineEnding: .lf, endsWithNewline: true)
        let data = try CSVFile.encode([["a", "é"]], format: format)
        let (rows, detected) = try CSVFile.decode(data)
        XCTAssertEqual(rows, [["a", "é"]])
        XCTAssertEqual(detected.encoding, .utf16)
    }

    func testUnencodableCharacterThrows() {
        let format = CSVFormat(encoding: .shiftJIS)
        XCTAssertThrowsError(try CSVFile.encode([["🙂"]], format: format)) { error in
            XCTAssertEqual(error as? CSVError, .unencodable(.shiftJIS))
        }
    }
}

final class GridTests: XCTestCase {
    func testPadsRaggedRows() {
        let grid = Grid(rows: [["a", "b", "c"], ["1"]])
        XCTAssertEqual(grid.columnCount, 3)
        XCTAssertEqual(grid.rows, [["a", "b", "c"], ["1", "", ""]])
    }

    func testReadOutsideIsEmpty() {
        let grid = Grid(rows: [["a"]])
        XCTAssertEqual(grid[5, 5], "")
        XCTAssertEqual(grid[-1, 0], "")
    }

    func testSetValueGrows() {
        var grid = Grid()
        grid.setValue("", row: 3, column: 3)
        XCTAssertEqual(grid.rowCount, 0)
        grid.setValue("x", row: 1, column: 2)
        XCTAssertEqual(grid.rows, [["", "", ""], ["", "", "x"]])
    }

    func testInsertAndRemoveRows() {
        var grid = Grid(rows: [["a", "b"], ["c", "d"]])
        grid.insertRows(at: 1)
        XCTAssertEqual(grid.rows, [["a", "b"], ["", ""], ["c", "d"]])
        grid.removeRows(in: 0...1)
        XCTAssertEqual(grid.rows, [["c", "d"]])
        grid.removeRows(in: 5...9)
        XCTAssertEqual(grid.rows, [["c", "d"]])
    }

    func testInsertAndRemoveColumns() {
        var grid = Grid(rows: [["a", "b"], ["c", "d"]])
        grid.insertColumns(at: 2)
        XCTAssertEqual(grid.rows, [["a", "b", ""], ["c", "d", ""]])
        grid.removeColumns(in: 0...0)
        XCTAssertEqual(grid.rows, [["b", ""], ["d", ""]])
        XCTAssertEqual(grid.columnCount, 2)
        grid.removeColumns(in: 0...1)
        XCTAssertEqual(grid.rowCount, 0)
        XCTAssertEqual(grid.columnCount, 0)
    }
}
