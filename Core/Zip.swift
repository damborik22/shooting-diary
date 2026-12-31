import Foundation

/// Reads and writes zip files, as far as spreadsheets and backups need it
enum Zip {
    struct Broken: Error {}

    static func read(_ data: Data) throws -> [String: Data] {
        let b = [UInt8](data)
        func n(_ at: Int, _ size: Int) throws -> Int {
            guard at >= 0, at + size <= b.count else { throw Broken() }
            return (0..<size).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) }
        }
        guard b.count >= 22 else { throw Broken() }
        var end = b.count - 22
        while try n(end, 4) != 0x06054b50 { end -= 1; if end < max(0, b.count - 66000) { throw Broken() } }
        var at = try n(end + 16, 4), files: [String: Data] = [:]
        for _ in 0..<(try n(end + 10, 2)) {
            guard try n(at, 4) == 0x02014b50 else { throw Broken() }
            let method = try n(at + 10, 2), packed = try n(at + 20, 4), size = try n(at + 24, 4)
            let nameLength = try n(at + 28, 2), local = try n(at + 42, 4)
            guard at + 46 + nameLength <= b.count, size <= 600_000_000 else { throw Broken() }
            let name = String(decoding: b[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            let start = try local + 30 + n(local + 26, 2) + n(local + 28, 2)
            guard start + packed <= b.count else { throw Broken() }
            switch method {
            case 0: files[name] = Data(b[start..<(start + packed)])
            case 8: files[name] = Data(try inflate(b, from: start, to: start + packed, size: size))
            default: throw Broken()
            }
            at += try 46 + nameLength + n(at + 30, 2) + n(at + 32, 2)
        }
        return files
    }

    /// Files are stored as they are, without compression
    static func write(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data(), list = Data()
        func n(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        for file in files {
            let name = Data(file.name.utf8), start = out.count
            // version 2.0, names in UTF-8, stored, 1 January 1980
            var facts = Data()
            for (value, size) in [(20, 2), (0x800, 2), (0, 2), (0, 2), (0x21, 2), (Int(crc(file.data)), 4),
                                  (file.data.count, 4), (file.data.count, 4), (name.count, 2), (0, 2)] { facts += n(value, size) }
            out += n(0x04034b50, 4)
            out += facts
            out += name
            out += file.data
            list += n(0x02014b50, 4)
            list += n(20, 2)
            list += facts
            for (value, size) in [(0, 2), (0, 2), (0, 2), (0, 4), (start, 4)] { list += n(value, size) }
            list += name
        }
        var end = n(0x06054b50, 4)
        for (value, size) in [(0, 4), (files.count, 2), (files.count, 2), (list.count, 4), (out.count, 4), (0, 2)] { end += n(value, size) }
        return out + list + end
    }

    private static let table: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
    }

    static func crc(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) }
    }

    // MARK: Inflate (RFC 1951)

    private struct Codes {
        var counts = [Int](repeating: 0, count: 16), symbols: [Int] = []
        init(_ lengths: [Int]) {
            for length in lengths { counts[length] += 1 }
            counts[0] = 0
            for length in 1..<16 { for (symbol, l) in lengths.enumerated() where l == length { symbols.append(symbol) } }
        }
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let farBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let farExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

    static func inflate(_ b: [UInt8], from: Int, to: Int, size: Int) throws -> [UInt8] {
        var at = from, held = 0, bits = 0, out: [UInt8] = []
        out.reserveCapacity(min(size, 50_000_000))
        func take(_ count: Int) throws -> Int {
            while bits < count {
                guard at < to else { throw Broken() }
                held |= Int(b[at]) << bits; at += 1; bits += 8
            }
            defer { held >>= count; bits -= count }
            return held & ((1 << count) - 1)
        }
        func symbol(_ codes: Codes) throws -> Int {
            var code = 0, first = 0, index = 0
            for length in 1..<16 {
                code |= try take(1)
                let count = codes.counts[length]
                if code - count < first { return codes.symbols[index + code - first] }
                index += count; first = (first + count) << 1; code <<= 1
            }
            throw Broken()
        }
        var last = false
        while !last {
            last = try take(1) == 1
            var literals: Codes, fars: Codes
            switch try take(2) {
            case 0:
                held = 0; bits = 0
                guard at + 4 <= to else { throw Broken() }
                let count = Int(b[at]) | Int(b[at + 1]) << 8
                at += 4
                guard at + count <= to else { throw Broken() }
                out += b[at..<(at + count)]; at += count
                continue
            case 1:
                literals = Codes([Int](repeating: 8, count: 144) + [Int](repeating: 9, count: 112) + [Int](repeating: 7, count: 24) + [Int](repeating: 8, count: 8))
                fars = Codes([Int](repeating: 5, count: 30))
            case 2:
                let l = try take(5) + 257, d = try take(5) + 1, c = try take(4) + 4
                var small = [Int](repeating: 0, count: 19)
                for i in [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15].prefix(c) { small[i] = try take(3) }
                let codes = Codes(small)
                var lengths: [Int] = []
                while lengths.count < l + d {
                    let s = try symbol(codes)
                    switch s {
                    case 16:
                        guard let previous = lengths.last else { throw Broken() }
                        lengths += [Int](repeating: previous, count: 3 + (try take(2)))
                    case 17: lengths += [Int](repeating: 0, count: 3 + (try take(3)))
                    case 18: lengths += [Int](repeating: 0, count: 11 + (try take(7)))
                    default: lengths.append(s)
                    }
                }
                guard lengths.count == l + d else { throw Broken() }
                literals = Codes(Array(lengths[..<l])); fars = Codes(Array(lengths[l...]))
            default: throw Broken()
            }
            while true {
                let s = try symbol(literals)
                if s < 256 { out.append(UInt8(s)); continue }
                if s == 256 { break }
                guard s - 257 < lengthBase.count else { throw Broken() }
                let length = lengthBase[s - 257] + (try take(lengthExtra[s - 257]))
                let f = try symbol(fars)
                guard f < farBase.count else { throw Broken() }
                let far = farBase[f] + (try take(farExtra[f]))
                guard far <= out.count, out.count + length <= size else { throw Broken() }
                for _ in 0..<length { out.append(out[out.count - far]) }
            }
            guard out.count <= size else { throw Broken() }
        }
        return out
    }
}
