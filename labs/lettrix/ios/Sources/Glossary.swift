import Foundation
import zlib

// Keep the compressed word list shared with the other clients. Inflate once,
// off the display thread, and decode only the entries a player actually sees.
actor Glossary {
    private var source: Data?

    private func load() -> Data? {
        if let source { return source }
        guard let url = Bundle.main.url(forResource: "glossary", withExtension: "gz"),
              let file = gzopen(url.path, "rb") else { return nil }
        defer { gzclose(file) }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = gzread(file, &chunk, 65536)
            if count < 0 { return nil }
            if count == 0 { break }
            data.append(contentsOf: chunk.prefix(Int(count)))
        }
        source = data
        return data
    }

    private var sortedWords: [String] = []

    func search(_ prefix: String, in words: Set<String>, limit: Int) -> [String] {
        if sortedWords.isEmpty { sortedWords = words.sorted() }
        var low = 0, high = sortedWords.count
        while low < high {
            let mid = (low + high) / 2
            if sortedWords[mid] < prefix { low = mid + 1 } else { high = mid }
        }
        return Array(sortedWords[low...].prefix(limit).prefix { $0.hasPrefix(prefix) })
    }

    func meaning(_ word: String) -> String? { entry(word)?.last }

    func entry(_ word: String) -> [String]? {
        guard let data = load(),
              let start = data.range(of: Data("\"\(word)\":".utf8))?.upperBound else { return nil }
        // Only an unquoted closing bracket can end the [part, definition] pair.
        var quoted = false, escaped = false
        for i in start..<data.endIndex {
            let byte = data[i]
            if escaped { escaped = false; continue }
            if byte == 92 { escaped = true }
            if byte == 34 { quoted.toggle() }
            if byte == 93 && !quoted {
                let entry = try? JSONDecoder().decode([String].self, from: data[start...i])
                return entry
            }
        }
        return nil
    }
}
