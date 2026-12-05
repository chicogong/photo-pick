/// Partition only the indices. Never enumerate the media library to build a grid.
struct ThumbnailPages {
    static let size = 180
    let count: Int

    var lastPage: Int { max(0, count - 1) / Self.size }
    func page(containing index: Int) -> Int {
        min(lastPage, max(0, index) / Self.size)
    }

    func range(on page: Int) -> Range<Int> {
        let start = max(0, min(lastPage, page)) * Self.size
        return start..<(start + min(Self.size, count - start))
    }
}
