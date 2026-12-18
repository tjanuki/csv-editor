import Foundation

/// A rectangular table of strings. Rows read from a file are padded to the widest row,
/// so every row always has `columnCount` cells.
public struct Grid: Equatable, Sendable {
    public private(set) var rows: [[String]]
    public private(set) var columnCount: Int

    public init(rows: [[String]] = []) {
        let width = rows.map(\.count).max() ?? 0
        self.columnCount = width
        self.rows = rows.map { $0.count < width ? $0 + Array(repeating: "", count: width - $0.count) : $0 }
    }

    public var rowCount: Int { rows.count }

    /// Reading outside the data returns an empty string.
    public subscript(row: Int, column: Int) -> String {
        guard row >= 0, row < rows.count, column >= 0, column < columnCount else { return "" }
        return rows[row][column]
    }

    /// Writing outside the data grows the grid; writing an empty string outside it does nothing.
    public mutating func setValue(_ value: String, row: Int, column: Int) {
        guard row >= 0, column >= 0 else { return }
        if row >= rows.count || column >= columnCount {
            if value.isEmpty { return }
            ensureSize(rows: row + 1, columns: column + 1)
        }
        rows[row][column] = value
    }

    public mutating func ensureSize(rows wantedRows: Int, columns wantedColumns: Int) {
        if wantedColumns > columnCount {
            let extra = wantedColumns - columnCount
            for i in rows.indices { rows[i].append(contentsOf: repeatElement("", count: extra)) }
            columnCount = wantedColumns
        }
        if wantedRows > rows.count {
            rows.append(contentsOf: repeatElement(Array(repeating: "", count: columnCount), count: wantedRows - rows.count))
        }
    }

    public mutating func insertRows(at index: Int, count: Int = 1) {
        guard count > 0, columnCount > 0, index >= 0, index <= rows.count else { return }
        rows.insert(contentsOf: repeatElement(Array(repeating: "", count: columnCount), count: count), at: index)
    }

    public mutating func removeRows(in range: ClosedRange<Int>) {
        let lower = max(range.lowerBound, 0), upper = min(range.upperBound, rows.count - 1)
        guard lower <= upper else { return }
        rows.removeSubrange(lower...upper)
    }

    public mutating func insertColumns(at index: Int, count: Int = 1) {
        guard count > 0, index >= 0, index <= columnCount, !rows.isEmpty else { return }
        let blanks = Array(repeating: "", count: count)
        for i in rows.indices { rows[i].insert(contentsOf: blanks, at: index) }
        columnCount += count
    }

    public mutating func removeColumns(in range: ClosedRange<Int>) {
        let lower = max(range.lowerBound, 0), upper = min(range.upperBound, columnCount - 1)
        guard lower <= upper else { return }
        for i in rows.indices { rows[i].removeSubrange(lower...upper) }
        columnCount -= upper - lower + 1
        if columnCount == 0 { rows = [] }
    }
}
