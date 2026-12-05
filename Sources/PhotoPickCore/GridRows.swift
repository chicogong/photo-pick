/// The grid lays out row numbers without enumerating the underlying assets.
struct GridRows {
    let count: Int
    let columns: Int

    init(count: Int, columns: Int) {
        self.count = max(0, count)
        self.columns = max(1, columns)
    }

    var rowCount: Int { count == 0 ? 0 : (count - 1) / columns + 1 }

    func row(containing index: Int) -> Int {
        max(0, min(index, count - 1)) / columns
    }

    func indices(in row: Int) -> Range<Int> {
        guard (0..<rowCount).contains(row) else { return 0..<0 }
        let first = row * columns
        return first..<(first + min(count - first, columns))
    }
}
