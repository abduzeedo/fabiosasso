import Foundation

func clamp(_ value: Float) -> Float { min(1, max(0, value)) }
func ease(_ value: Float) -> Float { 1 - pow(1 - value, 3) }

enum GameCue: String { case land, pop, score, move, flip, settle }

struct LetterPose {
    var letter: Character
    var x: Float
    var y: Float
    var scale: Float = 1
    var sx: Float = 1
    var sy: Float = 1
    var rx: Float = 0
    var ry: Float = 0
    var roll: Float = 0
    var lift: Float = 0
    var orange = false
}

struct ClearSpark {
    var center: SIMD2<Float>
    var radius: Float
    var angle: Float
    var color: SIMD4<Float>
}

struct ScoreTransfer {
    static let duration: Float = 0.54
    let points: Int
    let total: Int
    let origin: SIMD2<Float>
    let start: Float

    func progress(at time: Float) -> Float { clamp((time - start) / Self.duration) }
}

private struct Flight {
    var from: Float
    var to: Float
    var start: Float
    var velocity: Float
    var gravity: Float
    var startColumn: Float?
    var speed: Float { sqrt(velocity * velocity + 2 * gravity * max(0, to - from)) }
    var end: Float { start + (speed - velocity) / gravity }
    func y(at time: Float) -> Float {
        let t = max(0, time - start)
        return min(to, from + velocity * t + gravity * t * t / 2)
    }
}

private struct Impact {
    var id: Int
    var start: Float
    var speed: Float
    var strength: Float
    var side: Float

    func bounce(at time: Float, gloss: Bool) -> Float {
        var elapsed = time - start - (gloss ? 0.042 : 0)
        guard elapsed > 0 else { return 0 }
        var velocity = gloss ? min(8.7, 5.3 + 0.15 * speed) : min(7.2, 4.25 + 0.125 * speed)
        for _ in 0..<(gloss ? 3 : 2) {
            let duration = 2 * velocity / 98
            if elapsed < duration { return (velocity - 49 * elapsed) * elapsed }
            elapsed -= duration
            velocity *= gloss ? 0.53 : 0.47
        }
        return 0
    }
}

final class Play {
    private enum Phase { case falling, landing, extensionWindow, matched, popping, collapsing, over }
    private static let entryBeat: Float = 0.18
    private static let popDuration: Float = 0.40
    private static let popStagger: Float = 0.045

    private(set) var run: Round
    private var phase = Phase.falling
    private var deadline: Float = 0
    private var lockAt: Float?
    private var extended = false
    private var chain = 1
    private var flights: [Int: Flight] = [:]
    private var impacts: [Impact] = []
    private var popRanks: [Int: Int] = [:]
    private var popAt: Float = 0
    private var flipped: (Character, Float, Float)?
    private var spawnAt: Float = 0
    private var fallAt: Float = entryBeat
    private var smoothColumn: Float = 2
    private var lateralVelocity: Float = 0
    private(set) var transfer: ScoreTransfer?
    private var bankedScore = 0
    private var scoreAt: Float = -.infinity
    private var queueAt: Float = 0
    private var impactAt: Float?
    private var secondaryImpacts: [Float] = []
    private var popCues: [Float] = []
    private var pending: Input?
    private(set) var time: Float = 0
    private(set) var receipt: Receipt?
    var onImpact: (() -> Void)?
    var onCue: ((GameCue) -> Void)?
    var onScoreHit: (() -> Void)?
    var paused = false
    var reduced = false
    var over: Bool { phase == .over }
    var canPlay: Bool { phase == .falling || phase == .extensionWindow }

    enum Input { case left, right, back, flip, drop }

    init(lexicon: Lexicon, challenge: Bool = false) { run = Round(lexicon: lexicon, challenge: challenge) }

    func input(_ input: Input) {
        guard !paused, !over else { return }
        guard canPlay, let piece = run.active else {
            // Only buffer across a regular landing. A tap during a clear
            // must never send the next piece straight to the floor.
            if phase == .landing && run.ready.words.isEmpty { pending = input }
            return
        }
        switch input {
        case .left, .right:
            if run.move(input == .left ? -1 : 1), let active = run.active {
                onCue?(.move)
                if active.y < Float(run.floor(active.column)) {
                    if lockAt != nil { run.active?.speed = 0 }
                    lockAt = nil
                }
            }
        case .back, .flip:
            let direction = input == .back ? -1 : 1
            flipped = (piece.letter, time, Float(direction))
            run.flip(direction)
            onCue?(.flip)
        case .drop:
            land(hard: lockAt == nil)
        }
    }

    private func land(hard: Bool) {
        guard let piece = run.active else { return }
        let row = run.floor(piece.column)
        let entry = reduced ? 0 : entryLift
        let drop = Flight(from: piece.y - entry, to: Float(row), start: time,
                          velocity: piece.speed + 4.8, gravity: 151, startColumn: smoothColumn)
        run.lock()
        if hard {
            flights[piece.id] = drop
            impact(id: piece.id, column: piece.column, row: row, speed: drop.speed, at: drop.end)
        }
        phase = .landing
        deadline = hard ? drop.end : time
        lockAt = nil
    }

    private func impact(id: Int, column: Int, row: Int, speed: Float, at start: Float) {
        impacts.append(Impact(id: id, start: start, speed: speed, strength: 1, side: 0))
        for distance in 0...3 where row + distance < Round.rows {
            let offset = (row + distance) * Round.columns
            if distance > 0 {
                guard let support = run.board[offset + column] else { break }
                impacts.append(Impact(id: support.id, start: start + Float(distance) * 0.019,
                                      speed: speed, strength: pow(0.76, Float(distance)), side: 0))
            }
            guard distance < 2 else { continue }
            for side in [-1, 1] where (0..<Round.columns).contains(column + side) {
                guard let neighbor = run.board[offset + column + side] else { continue }
                impacts.append(Impact(id: neighbor.id, start: start + 0.012 + Float(distance) * 0.021,
                                      speed: speed, strength: distance == 0 ? 0.42 : 0.22, side: Float(side)))
            }
        }
        impactAt = start
    }

    private func spawn(extending: Bool = false) {
        guard !run.full else { phase = .over; return }
        run.spawn()
        phase = extending ? .extensionWindow : .falling
        deadline = time + 1.25
        spawnAt = time
        fallAt = time + Self.entryBeat
        queueAt = time
        smoothColumn = 2
        lateralVelocity = 0
        flipped = nil
        if let next = pending {
            pending = nil
            input(next)
        }
    }

    func advance(_ interval: Float) {
        guard !paused, !over else { return }
        let dt = min(1 / 30, max(0, interval))
        time += dt
        if let transfer, reduced || transfer.progress(at: time) >= 1 {
            bankedScore = transfer.total
            scoreAt = time
            self.transfer = nil
            onScoreHit?()
        }
        if let at = impactAt, time >= at {
            impactAt = nil
            onImpact?()
            onCue?(.land)
        }
        if let at = secondaryImpacts.first, time >= at {
            secondaryImpacts.removeAll { $0 <= time + 0.04 }
            onCue?(.settle)
        }
        if let at = popCues.first, time >= at {
            popCues.removeAll { $0 <= time }
            onCue?(.pop)
        }
        if let piece = run.active {
            let error = smoothColumn - Float(piece.column)
            let damping: Float = 37
            let change = lateralVelocity + damping * error
            let decay = exp(-damping * dt)
            smoothColumn = Float(piece.column) + (error + change * dt) * decay
            lateralVelocity = (lateralVelocity - change * damping * dt) * decay
        }
        switch phase {
        case .falling:
            if let at = lockAt {
                if time >= at { land(hard: false) }
            } else if time >= fallAt, var piece = run.active {
                let floor = Float(run.floor(piece.column))
                if drift(&piece, floor: floor, dt: dt) {
                    impact(id: piece.id, column: piece.column, row: Int(floor), speed: piece.speed, at: time)
                    lockAt = time + Float(max(245, 490 - 22 * run.level)) / 1_000
                }
                run.active = piece
            }
        case .extensionWindow:
            // If the player passes on extending the word, keep the waiting
            // letter at the top while the word clears and the stack settles.
            if time >= deadline { beginPop() }
        case .landing:
            guard time >= deadline else { return }
            if run.ready.words.isEmpty { chain = 1; spawn() }
            else if !extended && run.canExtend() { extended = true; spawn(extending: true) }
            else {
                pending = nil
                phase = .matched
                deadline = time + (reduced ? 0.045 : 0.155)
            }
        case .matched:
            if time >= deadline { beginPop() }
        case .popping:
            if time >= deadline { clear() }
        case .collapsing:
            guard time >= deadline else { return }
            if run.ready.words.isEmpty {
                if run.full && transfer != nil { return }
                chain = 1
                if run.active == nil { spawn() }
                else {
                    phase = .falling
                    fallAt = time + Self.entryBeat
                }
            } else {
                chain += 1
                phase = .matched
                deadline = time + (reduced ? 0.08 : 0.13)
            }
        case .over: break
        }
        impacts.removeAll { time - $0.start >= 0.510 }
        flights = flights.filter { $0.value.end > time }
    }

    private func drift(_ piece: inout Piece, floor: Float, dt: Float) -> Bool {
        var remaining = dt
        let edge = floor - 0.55
        if piece.y < edge {
            let terminal = 1 / max(0.295, 1.02 * pow(0.89, Float(run.level - 1)))
            let relative = piece.speed - terminal
            let decay = exp(-dt / 0.48)
            let travel = terminal * dt + relative * 0.48 * (1 - decay)
            let gap = edge - piece.y
            if travel < gap || travel <= 0 {
                piece.y += travel
                piece.speed = terminal + relative * decay
                return false
            }
            let glide = dt * gap / travel
            piece.y = edge
            piece.speed = terminal + relative * exp(-glide / 0.48)
            remaining -= glide
        }
        let distance = max(0, floor - piece.y)
        let delta = piece.speed * remaining + 21.5 * remaining * remaining
        if delta >= distance {
            piece.speed = sqrt(piece.speed * piece.speed + 86 * distance)
            piece.y = floor
            return true
        }
        piece.y += delta
        piece.speed += 43 * remaining
        return false
    }

    private func beginPop() {
        popRanks = [:]
        for word in run.ready.words {
            for (i, cell) in word.cells.enumerated() { popRanks[cell] = min(popRanks[cell] ?? i, i) }
        }
        popAt = time
        phase = .popping
        deadline = time + (reduced ? 0.11 : Self.popDuration + Float(popRanks.values.max() ?? 0) * Self.popStagger)
        if reduced { onCue?(.pop) }
        else {
            popCues = Set(popRanks.values).sorted().map { time + 0.135 + Float($0) * Self.popStagger }
        }
    }

    private func clear() {
        let previous = Dictionary(uniqueKeysWithValues: run.board.enumerated().compactMap { index, tile in
            tile.map { ($0.id, index / Round.columns) }
        })
        let cells = run.ready.cells.keys
        let origin = cells.reduce(SIMD2<Float>.zero) { center, cell in
            center + SIMD2(Float(cell % Round.columns) + 0.5, Float(cell / Round.columns) + 0.5)
        } / Float(max(1, cells.count))
        let cleared = run.clear(chain: chain)
        receipt = cleared
        if reduced {
            bankedScore = run.score
            onScoreHit?()
        } else {
            transfer = ScoreTransfer(points: cleared.total, total: run.score, origin: origin, start: time)
        }
        extended = false
        phase = .collapsing
        deadline = time + (reduced ? 0.075 : 0.15)
        var stagger = Array(repeating: 0, count: Round.columns)
        for index in run.board.indices.reversed() {
            guard let tile = run.board[index], let from = previous[tile.id] else { continue }
            let column = index % Round.columns
            let row = index / Round.columns
            guard from != row else { continue }
            let drop = Flight(from: Float(from), to: Float(row), start: time + Float(stagger[column]) * 0.018,
                              velocity: 0, gravity: 106)
            stagger[column] += 1
            if !reduced {
                flights[tile.id] = drop
                impacts.append(Impact(id: tile.id, start: drop.end, speed: drop.speed, strength: 1, side: 0))
                secondaryImpacts.append(drop.end)
                deadline = max(deadline, drop.end + 0.18)
            }
        }
        secondaryImpacts.sort()
    }

    var displayScore: Int { reduced || over ? run.score : bankedScore }

    func scoreBounce(digit: Int) -> (lift: Float, squash: Float) {
        guard !reduced, run.score > 0 else { return (0, 0) }
        let elapsed = time - scoreAt - Float(min(digit, 6)) * 0.009
        guard elapsed >= 0 else { return (0, 0) }
        if elapsed < 0.065 { return (0, 0.17 * (1 - ease(elapsed / 0.065))) }
        if elapsed < 0.275 {
            let t = (elapsed - 0.065) / 0.21
            return (0.23 * 4 * t * (1 - t), 0)
        }
        if elapsed < 0.335 {
            return (0, 0.10 * sin((elapsed - 0.275) / 0.06 * .pi))
        }
        let t = clamp((elapsed - 0.335) / 0.13)
        return (0.065 * 4 * t * (1 - t), 0)
    }

    func clearSparks() -> [ClearSpark] {
        guard !reduced, time - popAt < 0.53 + Self.popStagger * Float(popRanks.values.max() ?? 0) else { return [] }
        let colors: [SIMD3<Float>] = [SIMD3(1, 0.31, 0.13), SIMD3(0.72, 0.19, 0.06),
                                      SIMD3(1, 0.64, 0.27), SIMD3(1, 0.91, 0.65)]
        var sparks: [ClearSpark] = []
        for (cell, rank) in popRanks.sorted(by: { $0.key < $1.key }) {
            let age = time - popAt - Float(rank) * Self.popStagger - 0.135
            guard age >= 0, age < 0.33 else { continue }
            let t = age / 0.33
            let origin = SIMD2(Float(cell % Round.columns) + 0.5, Float(cell / Round.columns) + 0.40)
            for index in 0..<7 {
                let variation = sin(Float(cell * 19 + index * 13) * 3.71)
                let angle = Float(index) * (2 * .pi / 7) + variation * 0.24
                let distance = 0.17 + (0.37 + variation * 0.13) * ease(t)
                let center = origin + SIMD2(cos(angle) * distance, sin(angle) * distance + t * t * 0.16)
                let alpha = clamp(t / 0.12) * (1 - t * t)
                let radius = (0.041 + variation * 0.014) * (1 - 0.65 * t)
                sparks.append(ClearSpark(center: center, radius: radius, angle: angle + t * 2,
                                         color: SIMD4(colors[(index + cell) % colors.count], alpha)))
            }
        }
        return sparks
    }

    var queueProgress: Float { reduced ? 1 : ease(clamp((time - queueAt) / 0.25)) }

    private var entryLift: Float { 0.68 * (1 - ease(clamp((time - spawnAt) / 0.26))) }

    var flipProgress: (direction: Float, progress: Float)? {
        guard !reduced, let (_, at, direction) = flipped else { return nil }
        let progress = clamp((time - at) / 0.184)
        return progress < 1 ? (direction, progress) : nil
    }

    var markers: [Int: Int] {
        if phase == .landing || phase == .popping { return [:] }
        if !run.ready.words.isEmpty { return run.ready.cells }
        guard let piece = run.active else { return [:] }
        let cell = run.floor(piece.column) * Round.columns + piece.column
        guard run.board.indices.contains(cell) else { return [:] }
        // Only query on a changed board or a changed target, never on each frame.
        if let preview, preview.id == piece.id, preview.column == piece.column, preview.letter == piece.letter {
            return preview.cells
        }
        var board = run.board
        board[cell] = Tile(letter: piece.letter, id: piece.id)
        let ready = run.scan(board)
        let cells = ready.cells[cell] == nil ? [:] : ready.cells
        preview = (piece.id, piece.column, piece.letter, cells)
        return cells
    }

    private var preview: (id: Int, column: Int, letter: Character, cells: [Int: Int])?

    func letters(gloss: Bool = true) -> [LetterPose] {
        var letters: [LetterPose] = []
        var stack = Array(repeating: Float(Round.rows) + 0.5, count: Round.columns)
        for i in run.board.indices.reversed() {
            guard let tile = run.board[i] else { continue }
            let column = i % Round.columns
            let y = Float(i / Round.columns) + 0.5
            var pose = LetterPose(letter: tile.letter, x: Float(column) + 0.5, y: y)
            if !reduced, let flight = flights[tile.id] {
                let progress = clamp((time - flight.start) / max(flight.end - flight.start, 0.001))
                let arc = sin(progress * .pi)
                if let startColumn = flight.startColumn {
                    pose.x += (startColumn - Float(column)) * (1 - ease(progress))
                }
                pose.y = flight.y(at: time) + 0.5
                pose.roll = arc * 0.32 * handed(tile.id)
                pose.rx = arc * 0.22
                pose.ry = -arc * 0.115 * handed(tile.id)
                pose.lift = arc * 0.12
                pose.orange = flight.gravity == 151
                pose.sy *= 1 + 0.22 * arc
                pose.sx *= 1 - 0.095 * arc
            }
            applyImpacts(&pose, gloss: gloss, id: tile.id)
            pose.y = min(pose.y, stack[column] - 0.944)
            stack[column] = pose.y
            if phase == .popping, let rank = popRanks[i] {
                let delay = reduced ? 0 : Float(rank) * Self.popStagger
                let progress = clamp((time - popAt - delay) / (reduced ? 0.1 : Self.popDuration))
                if progress >= 1 { continue }
                pose.orange = true
                let vanish = clamp((progress - 0.18) / 0.82)
                pose.scale = (1 + 0.10 * sin(progress * .pi)) * (1 - vanish * vanish * (3 - 2 * vanish))
                if !reduced {
                    let ripple = sin(progress * 2 * .pi) * (1 - progress)
                    pose.sx *= 1 + 0.17 * ripple
                    pose.sy *= 1 - 0.12 * ripple
                    pose.y -= sin(progress * .pi) * 0.34
                    pose.rx -= progress * 1.6
                    pose.roll += progress * handed(tile.id) * 0.32
                }
            }
            vary(&pose, id: tile.id)
            letters.append(pose)
        }
        if let piece = run.active {
            var pose = LetterPose(letter: piece.letter,
                                  x: (reduced ? Float(piece.column) : smoothColumn) + 0.5,
                                  y: (reduced ? floorf(piece.y) : piece.y) + 0.5, orange: true)
            if !reduced {
                let age = time - spawnAt
                let float = clamp((Float(run.floor(piece.column)) - piece.y) / 0.9)
                let swing = sin(age * 2.56 + Float(piece.id) * 0.57)
                let enter = clamp(age / 0.26)
                pose.y -= entryLift
                pose.roll = float * (0.12 * swing + 0.035 * sin(age * 5.5)) + max(-0.21, min(0.21, lateralVelocity * 0.018))
                pose.rx = float * 0.105 * cos(age * 2.8) + 0.34 * (1 - enter)
                pose.ry = float * 0.105 * swing
                pose.lift = 0.38 * float
                if let (previous, at, direction) = flipped, time - at < 0.184 {
                    let angle = Float.pi * (1 - cos(.pi * clamp((time - at) / 0.184))) / 2
                    pose.ry += direction * (angle < .pi / 2 ? angle : angle - .pi)
                    if angle < .pi / 2 { pose.letter = previous }
                    pose.lift += 0.33 * sin(angle)
                }
            }
            applyImpacts(&pose, gloss: gloss, id: piece.id)
            vary(&pose, id: piece.id)
            letters.append(pose)
        }
        return letters
    }

    private func handed(_ id: Int) -> Float { sin(Float(id) * 73.39) < 0 ? -1 : 1 }

    private func vary(_ pose: inout LetterPose, id: Int) {
        pose.roll += sin(Float(id) * 13.7) * 0.065
        pose.rx += sin(Float(id) * 7.52) * 0.063
        pose.ry += cos(Float(id) * 18.31) * 0.052
    }

    private func applyImpacts(_ pose: inout LetterPose, gloss: Bool, id: Int) {
        guard !reduced else { return }
        for hit in impacts where hit.id == id && time >= hit.start && (gloss || time - hit.start < 0.395) {
            let age = time - hit.start
            let tail: Float = gloss ? clamp((0.49 - age) / 0.13) : 1
            let strength = tail * hit.strength * min(1, 0.42 + hit.speed * 0.038)
            let ring = (gloss ? 1.32 : 1) * strength * exp(-age / (gloss ? 0.130 : 0.102)) * sin(age / 0.027)
            if hit.strength == 1 {
                let hop = hit.bounce(at: time, gloss: gloss)
                let jelly = gloss ? strength * 0.46 * exp(-age / 0.168) * sin(age * .pi / 0.085)
                                  : strength * 0.34 * exp(-age / 0.135) * sin(age * .pi / 0.071)
                pose.sx *= 1 + jelly * 0.75
                pose.sy *= 1 - jelly
                pose.y += jelly * (gloss ? 0.37 : 0.23)
                pose.y -= hop
                pose.lift += hop * 0.48
                pose.roll += handed(id) * ring * 0.17
                pose.rx += ring * 0.18
            } else {
                pose.sx *= 1 + ring * 0.10
                pose.sy *= 1 - ring * 0.13
                pose.x += hit.side * ring * 0.092
                pose.y += ring * 0.071
                pose.roll += (hit.side == 0 ? handed(id) : hit.side) * ring * 0.11
                pose.rx -= ring * 0.106
            }
        }
    }
}
