import Foundation

/// Everything in one file: the diary and its photos
enum Backup {
    static func write(_ diary: Diary, photos: [(name: String, data: Data)]) throws -> Data {
        Zip.write([("diary.json", try encoder.encode(diary))] + photos.map { ("photos/\($0.name)", $0.data) })
    }

    static func read(_ data: Data) throws -> (diary: Diary, photos: [(name: String, data: Data)]) {
        let files = try Zip.read(data)
        guard let diary = files["diary.json"] else { throw Zip.Broken() }
        // names with a path in them could be written outside the folder of photos
        let photos = files.filter { $0.key.hasPrefix("photos/") }.map { (name: String($0.key.dropFirst(7)), data: $0.value) }
            .filter { !$0.name.isEmpty && !$0.name.contains("/") && !$0.name.hasPrefix(".") }
        return (try decoder.decode(Diary.self, from: diary), photos)
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .sortedKeys; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
