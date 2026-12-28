import Foundation

struct Tile: Equatable {
    var letter: Character
    var id: Int
}

struct Piece {
    var faces: [Character]
    var id: Int
    var column = 2
    var y: Float = 0
    var speed: Float = 0
    var letter: Character { faces[0] }
}

struct Reading {
    var text: String
    var cells: [Int]
    var axis: Int
    var points: Int
}

struct Match {
    var words: [Reading] = []
    var cells: [Int: Int] = [:]
    var points: Int { words.reduce(0) { $0 + $1.points } }
}

struct Receipt {
    var words: [String]
    var total: Int
    var bonus: Int
    var daily = false
}

struct Lexicon {
    let words: Set<String>
    let opening: [[Character]]

    init(words: Set<String>, starters: [String]) {
        self.words = words
        opening = starters.filter { $0.count == 3 && words.contains($0) }.map(Array.init)
    }

    static func bundled() throws -> Lexicon {
        func load(_ name: String) throws -> [String] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "txt") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isWhitespace).map(String.init)
        }
        return try Lexicon(words: Set(load("words")), starters: load("starters"))
    }
}

struct Round {
    static let columns = 6
    static let rows = 10
    static let points = [0, 0, 0, 100, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    static let lanes: [[Int]] = (0..<rows).map { row in (0..<columns).map { row * columns + $0 } }
        + (0..<columns).map { column in (0..<rows).map { $0 * columns + column } }

    let lexicon: Lexicon
    var board = Array<Tile?>(repeating: nil, count: columns * rows)
    var active: Piece?
    var queue: [[Character]] = []
    var ready = Match()
    let roundID = UUID().uuidString
    let day: Int
    let challenge: Bool
    private var turn = 0
    var clue: String { RankingsConfig.shared?.clue(day) ?? "" }
    var target: String { RankingsConfig.shared?.target(day) ?? "" }
    var hit = false
    var moves = ""
    var score = 0
    var found: [String] = []
    private var bag: [Character] = []
    private var serial = columns * rows
    private var dryDrops = 0
    private static let vowels = Array("AAAEEEEEIIIOOOUU")
    private static let consonants = Array("BBCCDDFGGHHJKLLLMMNNNNPQRRRRSSSSTTTTTVWWXYYZ")
    private static let pool = vowels + consonants

    var level: Int { min(12, 1 + found.count / 5) }
    var full: Bool { board.prefix(Self.columns).contains { $0 != nil } }

    init(lexicon: Lexicon, challenge: Bool = false, day: Int = RankingsConfig.day) {
        self.day = day
        self.challenge = challenge
        self.lexicon = lexicon
        if challenge {
            for _ in 0..<3 { queue.append(deal()) }
        } else { queue = opening() }
        spawn()
    }

    private mutating func deal() -> [Character] {
        if challenge, let config = RankingsConfig.shared {
            defer { turn += 1 }
            return config.hand(day: day, turn: turn)
        }
        if bag.isEmpty {
            bag = (Array("AAABCDEEEEFGHIIIJKLLMNNNOOOPRRRSSSTTTTUUW") + ["QXVYZ".randomElement()!]).shuffled()
        }
        let first = bag.removeLast()
        let other = Self.vowels.contains(first) ? Self.consonants : Self.vowels
        var faces = [first, other.randomElement()!]
        while faces.count < 4 {
            faces.append(Self.pool.filter { !faces.contains($0) }.randomElement()!)
        }
        return faces
    }

    private mutating func opening() -> [[Character]] {
        var candidates = lexicon.opening
        var faces = Array(repeating: [Character](), count: 3)
        for _ in 0..<3 {
            guard let word = candidates.randomElement() else { return [deal(), deal(), deal()] }
            for i in 0..<3 { faces[i].append(word[i]) }
            candidates.removeAll { next in (0..<3).contains { faces[$0].contains(next[$0]) } }
        }
        return faces.map { letters in
            let count = letters.filter { Self.vowels.contains($0) }.count
            let options = count == 0 ? Self.vowels : count == 3 ? Self.consonants : Self.pool
            return letters + [options.filter { !letters.contains($0) }.randomElement()!]
        }
    }

    func floor(_ column: Int) -> Int {
        for row in 0..<Self.rows where board[row * Self.columns + column] != nil { return row - 1 }
        return Self.rows - 1
    }

    mutating func spawn() {
        guard !full else { return }
        var faces = queue.removeFirst()
        queue.append(deal())
        if !challenge && dryDrops >= (level < 4 ? 3 : 5) {
            if let rescue = rescueFace(faces) { faces[3] = rescue }
            dryDrops = 0
        }
        active = Piece(faces: faces, id: serial)
        serial += 1
    }

    private func rescueFace(_ faces: [Character]) -> Character? {
        var trial = board
        var possible = Set<Character>()
        for column in 0..<Self.columns {
            let row = floor(column)
            guard row >= 0 else { continue }
            let index = row * Self.columns + column
            for letter in "ETAOINSHRDLCUMWFGYPBVKJXQZ" where !possible.contains(letter) {
                trial[index] = Tile(letter: letter, id: -1)
                guard !scan(trial).words.isEmpty else { continue }
                if faces.contains(letter) { return nil }
                possible.insert(letter)
            }
            trial[index] = nil
        }
        return possible.randomElement()
    }

    mutating func move(_ direction: Int) -> Bool {
        guard var piece = active else { return false }
        let column = piece.column + direction
        guard (0..<Self.columns).contains(column), piece.y <= Float(floor(column)) + 0.11 else { return false }
        piece.column = column
        piece.y = min(piece.y, Float(floor(column)))
        active = piece
        return true
    }

    mutating func flip(_ direction: Int) {
        guard var piece = active else { return }
        if direction > 0 { piece.faces.append(piece.faces.removeFirst()) }
        else { piece.faces.insert(piece.faces.removeLast(), at: 0) }
        active = piece
    }

    mutating func lock() {
        guard let piece = active else { return }
        let index = floor(piece.column) * Self.columns + piece.column
        guard board.indices.contains(index) else { return }
        moves += String(piece.column) + String(piece.letter)
        board[index] = Tile(letter: piece.letter, id: piece.id)
        active = nil
        ready = scan(board)
        dryDrops = ready.words.isEmpty ? dryDrops + 1 : 0
    }

    func scan(_ board: [Tile?]) -> Match {
        var result = Match()
        for (axis, lane) in Self.lanes.enumerated() {
            var best: [(Int, [Reading])] = [(0, [])]
            for end in 1...lane.count {
                var choice = best[end - 1]
                var text = ""
                for start in stride(from: end - 1, through: 0, by: -1) {
                    guard let tile = board[lane[start]] else { break }
                    text.insert(tile.letter, at: text.startIndex)
                    let length = end - start
                    let value = Self.points[length]
                    guard value > 0, best[start].0 + value > choice.0, lexicon.words.contains(text) else { continue }
                    let word = Reading(text: text, cells: Array(lane[start..<end]), axis: axis < Self.rows ? 1 : 2, points: value)
                    choice = (best[start].0 + value, best[start].1 + [word])
                }
                best.append(choice)
            }
            result.words += best[lane.count].1
        }
        for word in result.words {
            for cell in word.cells { result.cells[cell, default: 0] |= word.axis }
        }
        for i in result.words.indices where result.words[i].cells.contains(where: { result.cells[$0] == 3 }) {
            result.words[i].points *= 2
        }
        return result
    }

    func canExtend() -> Bool {
        guard !full, ready.points > 0 else { return false }
        var trial = board
        for column in 0..<Self.columns {
            let index = floor(column) * Self.columns + column
            for letter in queue[0] {
                trial[index] = Tile(letter: letter, id: -1)
                let check = scan(trial)
                if check.points > ready.points && check.words.contains(where: { word in
                    word.cells.contains(index) && word.cells.contains { ready.cells[$0] != nil }
                }) { return true }
            }
            trial[index] = nil
        }
        return false
    }

    mutating func clear(chain: Int) -> Receipt {
        var next = Array<Tile?>(repeating: nil, count: board.count)
        for column in 0..<Self.columns {
            var destination = board.count - Self.columns + column
            for i in stride(from: destination, through: column, by: -Self.columns) {
                guard let letter = board[i], ready.cells[i] == nil else { continue }
                next[destination] = letter
                destination -= Self.columns
            }
        }
        let bonus = next.allSatisfy { $0 == nil } ? 5_000 : 0
        moves += "!"
        let extra = hit ? 0 : ready.words.first { $0.text == target }?.points ?? 0
        if extra > 0 { hit = true }
        let receipt = Receipt(words: ready.words.map(\.text), total: (ready.points + extra) * chain + bonus, bonus: bonus, daily: extra > 0)
        found += receipt.words
        score += receipt.total
        board = next
        ready = scan(board)
        return receipt
    }
}
