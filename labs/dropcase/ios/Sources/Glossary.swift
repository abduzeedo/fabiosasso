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

    func search(_ prefix: String, in words: Set<String>, excluding hidden: Set<String>, limit: Int) -> [String] {
        if sortedWords.isEmpty { sortedWords = words.sorted() }
        var low = 0, high = sortedWords.count
        while low < high {
            let mid = (low + high) / 2
            if sortedWords[mid] < prefix { low = mid + 1 } else { high = mid }
        }
        return Array(sortedWords[low...].lazy.prefix { $0.hasPrefix(prefix) }.filter { !hidden.contains($0) }.prefix(limit))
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

/// A display policy can hide extra entries. It cannot add words to the game.
struct WordDisplayPolicy: Decodable {
    let version: Int
    let revision: Int
    let hiddenWords: Set<String>

    static let endpoint = URL(string: "https://steale.co/dropcase/word-rules.json")!
    static let cacheKey = "wordDisplayPolicy.v1"
    static let maximumBytes = 32_768

    static func parse(_ data: Data?) -> Self? {
        guard let data, data.count <= maximumBytes,
              let rule = try? JSONDecoder().decode(Self.self, from: data),
              rule.version == 1, (1...Int(Int32.max)).contains(rule.revision),
              rule.hiddenWords.count <= 512,
              rule.hiddenWords.allSatisfy({ word in
                  (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (65...90).contains($0) }
              }) else { return nil }
        return rule
    }

    static func refresh(after revision: Int) async -> Data? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRuleRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(from: endpoint)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType == "application/json", response.expectedContentLength <= Int64(maximumBytes) else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < maximumBytes else { return nil }
                data.append(byte)
            }
            guard let next = parse(data), next.revision > revision else { return nil }
            return data
        } catch {
            return nil
        }
    }
}

private final class NoRuleRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
