/// The web app's hashes and shuffle, bit for bit. JS `Math.imul` / `>>> 0` over UTF-16 code units
/// become UInt32 wrapping arithmetic (`&*`, `&+`) over `utf16`.
nonisolated enum Hash {
    /// FNV-1a (`hashId` in lib/mcq-present.ts).
    static func fnv1a(_ s: String, basis: UInt32 = 0x811c9dc5) -> UInt32 {
        var h = basis
        for unit in s.utf16 {
            h ^= UInt32(unit)
            h = h &* 0x01000193
        }
        return h
    }

    /// `seedFrom` in lib/srs.ts: never 0, because 0 means "no seed" to its callers.
    static func seedFrom(_ id: String, salt: UInt32 = 0) -> UInt32 {
        let h = fnv1a(id, basis: 0x811c9dc5 ^ salt)
        return h == 0 ? 1 : h
    }

    /// Deterministic Fisher–Yates keyed by `key` (`permute` in lib/present.ts); a 0 key acts as 1.
    static func permute(_ n: Int, key: UInt32) -> [Int] {
        var idx = Array(0..<n)
        var s = key == 0 ? 1 : key
        var i = n - 1
        while i > 0 {
            s = s &* 1664525 &+ 1013904223
            let j = Int(Double(s) / 4294967296 * Double(i + 1))
            idx.swapAt(i, j)
            i -= 1
        }
        return idx
    }
}
