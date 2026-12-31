import MetalKit
import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

extension Poster {
    var paper: Color { Color(rgb: self == .gloss ? 0xf5f0e5 : self == .relief ? 0xe5e9ed : 0xec4d32) }
    var ink: Color { Color(rgb: self == .gloss ? 0x181719 : self == .relief ? 0x364955 : 0x120e0b) }
    var key: Color { Color(rgb: self == .gloss ? 0xff562c : self == .relief ? 0x9adcd0 : 0xffda4b) }
    var guide: Color { Color(rgb: self == .gloss ? 0xff562c : self == .relief ? 0x23757b : 0xfffae6) }
    var radius: CGFloat { self == .gloss ? 30 : self == .relief ? 4 : 0 }
}

private let number: IntegerFormatStyle<Int> = .number.locale(Locale(identifier: "en_US"))

struct Stage: Equatable {
    let width: Float
    let height: Float
    let unit: Float
    let left: Float
    let top: Float
    let readout: Float
    let keys: Float
    let stripWidth: Float
    let landscape: Bool
    let hudScale: Float

    let stripLeft: Float

    init(_ size: CGSize) {
        width = Float(size.width)
        height = Float(size.height)
        landscape = width >= 610 && width >= height * 1.12
        // Adapt the chrome to the available window, including tablet multitasking.
        hudScale = 1 + min(0.6, max(0, (min(width, height) - 500) * 0.6 / 350))
        if landscape {
            // One centered playfield above a shared score, clue and queue baseline.
            keys = height - 46 * hudScale
            readout = keys - 12 * hudScale
            stripLeft = 24
            stripWidth = width - 2 * stripLeft
            let available = keys - 58 - 48
            unit = max(1, min(available / 10, (stripWidth - 32) / 6, 100))
            left = (width - 6 * unit) / 2
            top = 48 + max(0, available - 10 * unit) / 2
        } else {
            let columnLimit: Float = width >= 600 ? 92 : 65
            let reserve = 28 + 156 * hudScale
            unit = max(1, min((width - 44) / 6, (height - reserve) / 10, columnLimit))
            left = (width - 6 * unit) / 2
            top = 46 * hudScale + max(0, height - reserve - 10 * unit) * 0.42
            keys = height - 44 * hudScale
            readout = keys - 66 * hudScale
            stripWidth = max(1, min(520, width - 36, max(440, 6 * unit)))
            stripLeft = (width - stripWidth) / 2
        }
    }

    var board: CGRect {
        CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(unit * 6), height: CGFloat(unit * 10))
    }

    var stripCenter: Float { stripLeft + stripWidth / 2 }
    var stripRight: Float { stripLeft + stripWidth }
    var scoreWidth: Float { stripWidth * (landscape ? 0.24 : 0.60) }
    var clueWidth: Float { landscape ? min(520, stripWidth - 2 * (scoreWidth + 10)) : stripWidth }
    var headerInset: Float { landscape ? stripLeft : (width < 350 ? 8 : 17) }
    var nextSize: Float { min(35 * hudScale, stripWidth * 0.092 * hudScale) }
    var nextX: Float { stripRight - 1.8 * nextSize }
    var headerY: Float { 20 * hudScale }
    var home: HomeLayout { HomeLayout(width: width, height: height) }
}

struct HomeLayout {
    static let subtitleHeight: Float = 32
    let menuWidth: Float
    let logoUnit: Float
    let logoY: Float
    let subtitleY: Float
    let playY: Float
    let dailyHeight: Float
    let dailyY: Float
    let footerY: Float

    init(width: Float, height: Float) {
        menuWidth = max(1, min(346, width - 40))
        logoUnit = min(width / 6.85, height * 0.11, 102)
        dailyHeight = height < 660 ? 88 : 98
        footerY = height - 47
        dailyY = footerY - 23 - 14 - dailyHeight / 2
        let dailyTop = dailyY - dailyHeight / 2
        playY = min(height * 0.49, dailyTop - 27 - 18)
        subtitleY = playY - 27 - 34 - Self.subtitleHeight / 2
        logoY = subtitleY - Self.subtitleHeight / 2 - 8 - logoUnit * 0.76
    }
}

@MainActor
final class Studio: ObservableObject {
    enum Screen { case loading, splash, game, pause, over, help, info, words, rankings, error }

    struct Status: Equatable {
        var score = 0
        var level = 1
        var count = 0
        var letter = ""
        var next = ""
        var last = ""
        var highlighted = ""
        var earned = 0
        var column = 2
        var placed = 0
        var floor: Int?
        var markers: [Int: Int] = [:]
    }

    @Published var poster = Poster(rawValue: UserDefaults.standard.string(forKey: "poster") ?? "") ?? .gloss {
        didSet {
            titleTap = nil
            renderer?.poster = poster
            UserDefaults.standard.set(poster.rawValue, forKey: "poster")
            if screen == .splash || screen == .pause { sceneTime = 0 }
        }
    }
    @Published private(set) var screen = Screen.loading {
        didSet { titleTap = nil }
    }
    private var titleTap: (time: Float, position: Float)?
    private(set) var pendingChallenge: Bool?

    func shakeTitle(_ position: CGFloat) {
        guard !reduced else { return }
        titleTap = (sceneTime, Float(position))
        audio.play(.pop)
    }
    @Published private(set) var status = Status()
    @Published private(set) var renderer: GlossRenderer?
    @Published private(set) var best = UserDefaults.standard.integer(forKey: "best")
    @Published private(set) var error = ""
    @Published var haptics = true {
        didSet {
            UserDefaults.standard.set(haptics, forKey: "haptics")
            if haptics { scoreTap.impactOccurred(intensity: 0.8) }
        }
    }
    @Published var soundEnabled = !UserDefaults.standard.bool(forKey: "mute") {
        didSet {
            UserDefaults.standard.set(!soundEnabled, forKey: "mute")
            audio.muted = !soundEnabled
            if soundEnabled { audio.play(.pop) }
        }
    }
    let glossary = Glossary()
    private var wordDisplayPolicy = WordDisplayPolicy.parse(UserDefaults.standard.data(forKey: WordDisplayPolicy.cacheKey))
    @Published private(set) var hiddenWords: Set<String> = []

    func refreshWordDisplayPolicy() async {
        guard let data = await WordDisplayPolicy.refresh(after: wordDisplayPolicy?.revision ?? 0),
              let next = WordDisplayPolicy.parse(data),
              next.revision > (wordDisplayPolicy?.revision ?? 0) else { return }
        wordDisplayPolicy = next
        hiddenWords = next.hiddenWords
        UserDefaults.standard.set(data, forKey: WordDisplayPolicy.cacheKey)
    }

    func canShowWord(_ word: String) -> Bool {
        lexicon?.words.contains(word) == true && !hiddenWords.contains(word)
    }
    @Published private(set) var collected = Set(UserDefaults.standard.stringArray(forKey: "collection") ?? [])
    @Published private(set) var didPractice = UserDefaults.standard.bool(forKey: "didPractice")

    var cloudProgress: CloudProgress {
        CloudProgress(best: best, words: collected, tutorialComplete: didPractice)
    }

    func restoreProgress(_ progress: CloudProgress) {
        let defaults = UserDefaults.standard
        if progress.best > best {
            best = progress.best
            defaults.set(best, forKey: "best")
        }
        if !progress.words.isSubset(of: collected) {
            collected.formUnion(progress.words)
            defaults.set(Array(collected), forKey: "collection")
        }
        if progress.tutorialComplete && !didPractice {
            didPractice = true
            defaults.set(true, forKey: "didPractice")
        }
    }
    @Published private(set) var meaning = ""
    private var noteStart: Float = 0
    private var hintUntil: Float = 0
    @Published private(set) var showingHint = false

    func revealHint() {
        guard let play, play.run.challenge, !play.run.hit else { return }
        hintUntil = play.time + 6
        showingHint = true
    }
    private var returnTo = Screen.splash
    private(set) var lexicon: Lexicon?
    private(set) var play: Play?
    private var sceneTime: Float = 0
    private var scoreLayout: (stage: Stage, style: Poster, score: Int, digits: [PointLetter])?
    private let hopSeed = Float.random(in: 0...100)
    let wobble = DeviceWobble()
    var reduced = false
    private let tap = UIImpactFeedbackGenerator(style: .light)
    private let scoreTap = UIImpactFeedbackGenerator(style: .light)
    private let audio = GameAudio()

    init() {
        if UserDefaults.standard.object(forKey: "haptics") != nil {
            haptics = UserDefaults.standard.bool(forKey: "haptics")
        }
        audio.muted = !soundEnabled
    }

    func load() async {
        guard screen == .loading else { return }
        hiddenWords = wordDisplayPolicy?.hiddenWords ?? []
        do {
            let lexicon = try await Task.detached(priority: .userInitiated) { try Lexicon.bundled() }.value
            self.lexicon = lexicon
            guide = try Guide.load()
            let loaded = try GlossRenderer()
            loaded.poster = poster
            loaded.frame = { [weak self] dt, size in
                guard let self else { return GlossFrame() }
                let stage = Stage(size)
                let letters = self.draw(dt, stage: stage)
                let sparks = self.screen == .game ? self.play?.clearSparks() ?? [] : []
                return GlossFrame(letters: letters, sparks: sparks.map { spark in
                    var spark = spark
                    spark.center = SIMD2(stage.left, stage.top) + spark.center * stage.unit
                    spark.radius *= stage.unit
                    if self.poster != .gloss {
                        let t = spark.color.x - spark.color.y
                        let rgb = self.poster == .relief ? SIMD3<Float>(0.15, 0.56, 0.58) : SIMD3<Float>(1, 0.85, 0.24)
                        spark.color = SIMD4(rgb + (1 - rgb) * (0.7 - t), spark.color.w)
                    }
                    return spark
                })
            }
            renderer = loaded
            screen = .splash
        } catch {
            self.error = String(describing: error)
            screen = .error
        }
    }

    var challenge: Bool { play?.run.challenge == true }
    func start() { begin(challenge: screen != .splash && challenge) }
    func begin(challenge: Bool) {
        guard let lexicon else { return }
        if screen == .splash && !didPractice {
            pendingChallenge = challenge
            help()
            return
        }
        let round = Play(lexicon: lexicon, challenge: challenge)
        round.onImpact = { [weak self] in
            guard let self, self.haptics else { return }
            self.tap.impactOccurred(intensity: 0.65)
            self.tap.prepare()
        }
        audio.prepare()
        round.onCue = { [weak self] cue in self?.audio.play(cue) }
        round.onScoreHit = { [weak self] in
            guard let self else { return }
            self.audio.play(.score)
            if self.haptics {
                self.scoreTap.impactOccurred(intensity: 0.80)
                self.scoreTap.prepare()
            }
        }
        if haptics {
            tap.prepare()
            scoreTap.prepare()
        }
        meaning = ""
        play = round
        showingHint = challenge
        hintUntil = 6
        status = Status()
        sceneTime = 0
        renderer?.resetClock()
        screen = .game
    }

    func returnHome() {
        play = nil
        status = Status()
        showingHint = false
        meaning = ""
        pendingChallenge = nil
        returnTo = .splash
        sceneTime = 0
        renderer?.resetClock()
        screen = .splash
    }

    func settings() {
        sceneTime = 0
        screen = .pause
    }

    func pause() {
        guard screen == .game else { return }
        play?.paused = true
        sceneTime = 0
        screen = .pause
    }

    func resume() {
        guard play != nil else { sceneTime = 0; screen = .splash; return }
        play?.paused = false
        renderer?.resetClock()
        screen = .game
    }

    private(set) var guide: Guide?
    @Published private(set) var lesson = 0

    func selectLesson(_ index: Int) {
        lesson = index
        sceneTime = 0
    }

    func practice(_ input: Play.Input) {
        guard screen == .help else { return }
        switch (lesson, input) {
        case (0, .right): audio.play(.move)
        case (1, .flip): audio.play(.flip)
        case (2, .drop): audio.play(.land)
        default: return
        }
        selectLesson(lesson + 1)
    }

    func help(info: Bool = false) {
        selectLesson(0)
        returnTo = screen
        play?.paused = true
        screen = info ? .info : .help
    }

    var scoreToPost: Round? { returnTo == .over ? play?.run : nil }
    func rankings() {
        returnTo = screen
        screen = .rankings
    }

    func words() {
        returnTo = screen
        screen = .words
    }

    func closeHelp() {
        if screen == .help {
            if lesson == 3 || pendingChallenge != nil {
                didPractice = true
                UserDefaults.standard.set(true, forKey: "didPractice")
            }
            if let mode = pendingChallenge {
                pendingChallenge = nil
                begin(challenge: mode)
                return
            }
        }
        if returnTo == .game { resume() }
        else { screen = returnTo }
    }

    func input(_ input: Play.Input) {
        guard screen == .game else { return }
        play?.input(input)
    }

    private func updateStatus(_ play: Play) {
        let round = play.run
        let active = round.active
        let next = String(round.queue.prefix(2).map { $0[0] })
        var incoming = Status(score: play.displayScore, level: round.level, count: round.found.count,
                              letter: active.map { String($0.letter) } ?? "",
                              next: next,
                              last: play.receipt?.words.joined(separator: " + ") ?? "",
                              earned: play.transfer == nil ? play.receipt?.total ?? 0 : 0,
                              column: active?.column ?? status.column,
                              placed: round.board.reduce(0) { $0 + ($1 == nil ? 0 : 1) },
                              markers: play.markers)
        if play.canPlay, let active, Float(round.floor(active.column)) - active.y >= 0.68 {
            incoming.floor = round.floor(active.column)
        }
        if showingHint && (play.time >= hintUntil || incoming.count != status.count || round.hit) {
            showingHint = false
        }
        if incoming.count != status.count {
            noteStart = play.time
            let before = collected.count
            collected.formUnion(round.found.suffix(max(0, incoming.count - status.count)))
            if collected.count != before { UserDefaults.standard.set(Array(collected), forKey: "collection") }
        }
        if let words = play.receipt?.words, !words.isEmpty, play.transfer == nil {
            incoming.highlighted = words[min(words.count - 1, Int((play.time - noteStart) / 5))]
        }
        if incoming.highlighted != status.highlighted {
            meaning = ""
            let word = incoming.highlighted
            if !word.isEmpty {
                Task {
                    let text = await glossary.meaning(word)
                    guard self.play === play, status.highlighted == word else { return }
                    meaning = text ?? ""
                }
            }
        }
        if incoming != status { status = incoming }
        if round.score > best {
            best = round.score
            UserDefaults.standard.set(best, forKey: "best")
        }
        if play.over {
            sceneTime = 0
            screen = .over
        }
    }

    private func draw(_ dt: Float, stage: Stage) -> [PointLetter] {
        guard let catalog = renderer?.catalog else { return [] }
        if !reduced { wobble.step(dt) }
        sceneTime += min(0.09, dt)
        switch screen {
        case .help: return Guide.example(lesson, reduced ? 1.5 : sceneTime, stage)
        case .splash:
            let home = stage.home
            let unit = home.logoUnit
            return catalog.title.enumerated().compactMap { index, item in
                guard let letter = item.letter.first else { return nil }
                let progress = reduced ? 1 : clamp((sceneTime - Float(index) * 0.028) / 0.42)
                let lift = sin(progress * .pi) * (1 - progress)
                let x = stage.width / 2 + (item.x - 2.5) * unit
                let y = home.logoY + (item.y - 0.45 - 0.34 * (1 - ease(progress))) * unit
                var pose = LetterPose(letter: letter, x: x, y: y, scale: 0.78 + 0.22 * ease(progress),
                                      sx: item.sx, sy: item.sy, rx: lift * 0.55, ry: -lift * 0.28,
                                      roll: item.rz, lift: lift * 0.23)
                animateTitle(&pose, index, catalog.title.count, unit)
                wobble.apply(&pose, index: index, unit: unit)
                return PointLetter(pose: pose, unit: unit)
            }
        case .game:
            guard let play else { return [] }
            play.reduced = reduced
            play.advance(dt)
            updateStatus(play)
            if play.over { return interlude(status.score.formatted(number), stage: stage, catalog: catalog) }
            var letters = play.letters(gloss: poster == .gloss).enumerated().map { index, letter in
                var pose = letter
                wobble.apply(&pose, index: index, unit: 1)
                pose.x = stage.left + pose.x * stage.unit
                pose.y = stage.top + pose.y * stage.unit
                return PointLetter(pose: pose, unit: stage.unit)
            }
            // Miniature of the splash lettering, in the same Metal pass.
            let logoUnit: Float = 15 * stage.hudScale
            for item in catalog.title {
                guard let letter = item.letter.first else { continue }
                let pose = LetterPose(letter: letter, x: (stage.landscape ? stage.stripLeft : 17) + (item.x + 0.5) * logoUnit,
                                      y: stage.headerY + (item.y - 0.45) * logoUnit,
                                      sx: item.sx, sy: item.sy, roll: item.rz)
                letters.append(PointLetter(pose: pose, unit: logoUnit))
            }
            // Reuse resting glyph positions during the bounce and points flight.
            if scoreLayout?.stage != stage || scoreLayout?.style != poster || scoreLayout?.score != play.displayScore {
                let size = min(37, max(28, stage.unit * 0.58 + (stage.hudScale - 1) * 25)) * stage.hudScale
                let digits = typeset(play.displayScore.formatted(number), width: stage.scoreWidth, unit: size,
                                     x: stage.stripLeft, y: stage.keys, centered: false, catalog: catalog)
                scoreLayout = (stage, poster, play.displayScore, digits)
            }
            let scoreLetters = scoreLayout?.digits ?? []
            for (index, item) in scoreLetters.enumerated() {
                var digit = item
                let bounce = play.scoreBounce(digit: index)
                digit.pose.y += (bounce.squash * 0.28 - bounce.lift) * digit.unit
                digit.pose.rx += bounce.lift * 0.8
                digit.pose.lift += bounce.lift * 0.85
                digit.pose.sx *= 1 + bounce.squash * 0.35
                digit.pose.sy *= 1 + bounce.lift * 0.16 - bounce.squash
                letters.append(digit)
            }
            if let transfer = play.transfer, let first = scoreLetters.first, let last = scoreLetters.last {
                let target = SIMD2((first.pose.x + last.pose.x) / 2, stage.keys)
                letters += pointsInFlight(transfer, at: play.time, stage: stage, target: target, catalog: catalog)
            }
            let nextSize = stage.nextSize
            let advance = play.queueProgress
            let queueX = stage.nextX + nextSize * 0.40
            for (index, letter) in status.next.enumerated() {
                let first = index == 0
                let x = queueX + (first ? 1 - advance : 1) * nextSize
                let pose = LetterPose(letter: letter, x: x, y: stage.keys,
                                      scale: first ? 0.79 + advance * 0.21 : 0.79 * min(1, advance * 2),
                                      ry: first ? 0 : (advance - 1) * 1.2, roll: first ? -0.055 : 0.062)
                letters.append(PointLetter(pose: pose, unit: nextSize))
            }
            return letters
        case .over: return interlude(status.score.formatted(number), stage: stage, catalog: catalog)
        case .pause: return interlude(play == nil ? "SETTINGS" : "PAUSED", stage: stage, catalog: catalog)
        default: return []
        }
    }

    private func pointsInFlight(_ award: ScoreTransfer, at time: Float, stage: Stage,
                                target: SIMD2<Float>, catalog: GlyphCatalog) -> [PointLetter] {
        let phase = award.progress(at: time)
        let travel = clamp((phase - 0.18) / 0.82)
        let t = travel * travel * (3 - 2 * travel)
        let launch = SIMD2(stage.left, stage.top) + award.origin * stage.unit
        let center = launch + (target - launch) * t
        let arc = sin(t * .pi)
        let size = min(36, stage.unit * 0.62) * (0.65 + 0.35 * ease(clamp(phase / 0.18)))
        let shrink = 1 - 0.96 * pow(t, 4)
        let width = stage.width * 0.32
        let x = max(width / 2 * shrink, min(stage.width - width / 2 * shrink, center.x))
        let y = max(40, center.y - 15 * (1 - t) - min(67, stage.unit * 1.2) * arc)
        return typeset("+" + award.points.formatted(number), width: width * shrink, unit: size * shrink,
                       x: x, y: y, centered: true, catalog: catalog).map { item in
            var glyph = item
            glyph.pose.orange = true
            glyph.pose.ry -= 0.20 * arc
            glyph.pose.lift += 0.24 + 0.35 * arc
            return glyph
        }
    }

    private func typeset(_ text: String, width: Float, unit: Float, x: Float, y: Float, centered: Bool,
                         catalog: GlyphCatalog) -> [PointLetter] {
        let glyphs = text.compactMap { letter -> (Character, Float)? in
            if letter == "+" { return (letter, 0.49) }
            return catalog.glyphs[String(letter)].map { (letter, $0.width) }
        }
        let gap: Float = 0.079
        let total = glyphs.reduce(-gap) { $0 + $1.1 * ($1.0 == "," ? 0.41 : 1) + gap }
        guard total > 0 else { return [] }
        let unit = min(unit, width / total)
        var start = x - (centered ? total * unit / 2 : 0)
        return glyphs.enumerated().flatMap { index, glyph -> [PointLetter] in
            let accent = glyph.0 == ","
            let scale: Float = accent ? 0.41 : 1
            let advance = glyph.1 * scale * unit
            let pose = LetterPose(letter: glyph.0, x: start + advance / 2, y: y + (accent ? unit * 0.345 : 0),
                                  scale: scale, roll: sin(Float(index) * 2.4 - 0.8) * 0.049,
                                  lift: 0.04, orange: accent)
            start += advance + gap * unit
            if glyph.0 == "+" {
                // Two short strokes of the same rounded type make the plus.
                var stroke = LetterPose(letter: "I", x: pose.x, y: y, sx: 0.68, sy: 0.57, lift: 0.04)
                let vertical = PointLetter(pose: stroke, unit: unit)
                stroke.roll = .pi / 2
                stroke.lift += 0.012
                return [vertical, PointLetter(pose: stroke, unit: unit)]
            }
            return [PointLetter(pose: pose, unit: unit)]
        }
    }

    private func animateTitle(_ pose: inout LetterPose, _ index: Int, _ count: Int, _ unit: Float) {
        guard !reduced else { return }
        let beat = max(0, sceneTime - 0.38) / 0.70
        let cycle = floor(beat)
        let lead = Int(abs(sin(cycle * 17.13 + hopSeed)) * 997) % count
        let distance = (index - lead + count) % count
        let t = clamp((beat - cycle - Float(distance) * 0.12) / 0.56)
        let jump = sin(.pi * t) * (distance == 0 ? 1 : distance == 1 ? 0.55 : 0)
        let tilt: Float = lead.isMultiple(of: 2) ? 1 : -1
        let phase = sceneTime * 4.1 - Float(index) * 0.9
        pose.y += unit * (0.041 * sin(phase) - 0.205 * jump)
        pose.roll += 0.02 * cos(phase) + tilt * 0.13 * jump
        pose.ry += 0.14 * jump * tilt
        let stretch = 0.12 * jump * cos(4 * .pi * (t - 0.5))
        pose.sx *= 1 - stretch
        pose.sy *= 1 + stretch
        guard let tap = titleTap else { return }
        let distanceFromTap = abs(Float(index) - floor(tap.position * Float(count)))
        let f = clamp((sceneTime - tap.time - distanceFromTap * 0.038) / 0.59)
        let ring = sin(f * .pi * 6) * (1 - f) * (1 - f)
        switch poster {
        case .gloss:
            pose.sx *= 1 + ring * 0.32
            pose.sy *= 1 - ring * 0.29
            pose.roll += ring * 0.32
        case .relief:
            let lift = sin(f * .pi)
            pose.y -= lift * unit * 0.28
            pose.ry += lift * 0.65
            pose.lift += lift * 0.32
        case .punch:
            pose.x += unit * ring * 0.17
            pose.roll += ring * 0.23
            pose.sy *= 1 + abs(ring) * 0.26
        }
    }

    private func interlude(_ text: String, stage: Stage, catalog: GlyphCatalog) -> [PointLetter] {
        let paused = text == "PAUSED" || text == "SETTINGS"
        let width = paused ? min(stage.width * 0.83, stage.height * 0.52, 500) : min(stage.width - 52, 510)
        return typeset(text, width: width, unit: 128, x: stage.width / 2,
                y: stage.height * (paused ? 0.21 : 0.34), centered: true, catalog: catalog).enumerated().map { index, item in
            var sprite = item
            if paused {
                let offset = Float(index) - Float(text.count - 1)/2
                let age = sceneTime - Float(index) * 0.045
                let drop = reduced ? 1 : clamp(age / 0.22)
                let t = reduced ? 1 : clamp((age - 0.22) / 0.32)
                let hop = sin(.pi * t) * (1 - t) * 0.32
                let squeeze = sin(4 * .pi * t) * (1 - t) * 0.18
                sprite.pose.orange = index == 2
                sprite.pose.roll += offset * 0.075
                sprite.pose.y += sprite.unit * (offset * offset * 0.045 - 0.14 - hop - 0.52 * (1 - drop * drop))
                sprite.pose.rx -= (1 - drop) * 0.7
                sprite.pose.sx *= 1 + squeeze
                sprite.pose.sy *= 1 - squeeze
                animateTitle(&sprite.pose, index, text.count, sprite.unit)
                return sprite
            }
            guard !reduced else { return sprite }
            let t = clamp((sceneTime - Float(index) * 0.028) / 0.26)
            sprite.pose.y -= sprite.unit * (0.33 * (1 - t * t) + sin(t * .pi) * 0.04)
            sprite.pose.rx -= (1 - t) * 0.62
            return sprite
        }
    }
}

private final class GameMetalView: MTKView {
    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.width * bounds.height
        guard area > 0 else { return }
        // Keep the board sharp without rendering the whole transparent layer
        // at the panel's full 3× density.
        let pixelBudget: CGFloat = traitCollection.userInterfaceIdiom == .pad ? 2_500_000 : 1_080_000
        let density = min(traitCollection.displayScale, 2, sqrt(pixelBudget / area))
        let target = CGSize(width: (bounds.width * density).rounded(), height: (bounds.height * density).rounded())
        if drawableSize != target { drawableSize = target }
    }
}

private struct MetalStage: UIViewRepresentable {
    let renderer: GlossRenderer
    let suspended: Bool

    func makeUIView(context: Context) -> MTKView {
        let view = GameMetalView(frame: .zero, device: renderer.device)
        view.autoResizeDrawable = false
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = renderer.samples
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isOpaque = false
        view.layer.isOpaque = false
        view.backgroundColor = .clear
        view.preferredFramesPerSecond = 60
        view.delegate = renderer
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        if view.isPaused && !suspended { renderer.resetClock() }
        view.isPaused = suspended
    }
}

@main
struct DropcaseApp: App {
    init() {
        for style in Poster.allCases {
            if let url = Bundle.main.url(forResource: style.rawValue, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    var body: some Scene {
        WindowGroup { DropcaseView().preferredColorScheme(.light) }
    }
}

struct DropcaseView: View {
    private static let draftingPlate = Bundle.main.path(forResource: "relief-grid", ofType: "png")
        .flatMap { UIImage(contentsOfFile: $0)?.cgImage }

    @StateObject private var studio = Studio()
    @StateObject private var gameCenter = GameCenterSession()
    @State private var changingIcon = false
    @State private var iconFailed = false
    @State private var confirmingExit = false
    private var style: Poster { studio.poster }
    private var ink: Color { style.ink }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.height < 540 && [.splash, .pause, .over].contains(studio.screen) {
                ScrollView {
                    stageContent(CGSize(width: geometry.size.width, height: 540))
                }
            } else {
                stageContent(geometry.size)
            }
        }
        .ignoresSafeArea(.container, edges: studio.screen == .game ? .bottom : [])
        .task {
            studio.reduced = reduced
            await studio.load()
            Task { await studio.refreshWordDisplayPolicy() }
            if scenePhase == .active { gameCenter.start() }
        }
        .onChange(of: scenePhase == .active && !reduced && (studio.screen == .splash || studio.screen == .game), initial: true) { _, enabled in
            studio.wobble.enable(enabled)
        }
        .onDisappear { studio.wobble.enable(false) }
        .onChange(of: gameCenter.playerID) { _, _ in gameCenter.scheduleCloudSave(for: studio) }
        .onChange(of: studio.cloudProgress) { _, _ in gameCenter.scheduleCloudSave(for: studio) }
        .onChange(of: reduced) { _, value in studio.reduced = value }
        .onChange(of: scenePhase) { _, value in
            if value != .active { studio.pause() }
            else if studio.screen != .loading {
                gameCenter.start()
                gameCenter.scheduleCloudSave(for: studio)
            }
        }
    }

    private func stageContent(_ size: CGSize) -> some View {
        let stage = Stage(size)
        return ZStack {
            style.paper.ignoresSafeArea()
            if style == .relief, let plate = Self.draftingPlate {
                Image(decorative: plate, scale: 3).resizable()
                    .frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if studio.screen == .game { playing(stage) }
            if [.game, .pause, .splash, .over].contains(studio.screen), let renderer = studio.renderer {
                MetalStage(renderer: renderer, suspended: scenePhase != .active)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if studio.screen != .game {
                overlay(stage)
                    .id(studio.screen)
                    .transition(.opacity.combined(with: .offset(y: reduced ? 0 : 14)))
                if studio.screen == .splash || studio.screen == .pause {
                    let home = studio.screen == .splash
                    let y = home ? stage.home.logoY : stage.height * 0.21
                    let width = home ? stage.home.logoUnit * 6.8 : min(stage.width * 0.85, stage.height * 0.54, 510)
                    let height = home ? stage.home.logoUnit * 1.6 : width * 0.28
                    Color.clear.frame(width: CGFloat(width), height: CGFloat(height))
                        .contentShape(Rectangle())
                        .onTapGesture { point in studio.shakeTitle(point.x / CGFloat(width)) }
                        .position(x: CGFloat(stage.width / 2), y: CGFloat(y))
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(reduced ? nil : .easeOut(duration: 0.23), value: studio.screen)
        .animation(reduced ? nil : .easeInOut(duration: 0.32), value: style)
        .foregroundStyle(ink)
        .focusable()
        .focusEffectDisabled()
        .alert(studio.screen == .over ? "Leave without posting?" : "End this round?", isPresented: $confirmingExit) {
            Button("Cancel", role: .cancel) {}
            Button("Return home", role: .destructive, action: studio.returnHome)
        } message: {
            Text(studio.screen == .over ? "You won’t be able to post this score later." : "Your progress in this round will be lost.")
        }
        .onKeyPress { key in
            guard studio.screen == .game else { return .ignored }
            switch key.key {
            case .leftArrow: studio.input(.left)
            case .rightArrow: studio.input(.right)
            case .upArrow, "d": studio.input(.flip)
            case "a": studio.input(.back)
            case .downArrow, .space: studio.input(.drop)
            case .escape: studio.pause()
            default: return .ignored
            }
            return .handled
        }
    }

    @ViewBuilder
    private func playing(_ stage: Stage) -> some View {
        let status = studio.status
        let rect = stage.board
        if stage.landscape {
            let radius = min(style.radius, CGFloat(stage.unit) * 0.35)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.white.opacity(style == .punch ? 0.08 : 0.36))
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(ink.opacity(0.10), lineWidth: 1)
                }
                .frame(width: rect.width + 20, height: rect.height + 20)
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
            let cell = CGFloat(stage.unit)
            RoundedRectangle(cornerRadius: radius * 0.65)
                .fill(style.guide.opacity(0.065))
                .frame(width: cell, height: rect.height)
                .position(x: rect.minX + (CGFloat(status.column) + 0.5) * cell, y: rect.midY)
                .animation(reduced ? nil : .easeOut(duration: 0.12), value: status.column)
                .allowsHitTesting(false)
        }
        Canvas { context, _ in
            for row in 0..<10 {
                for column in 0..<6 {
                    let x = rect.minX + CGFloat(column) * CGFloat(stage.unit)
                    let y = rect.minY + CGFloat(row) * CGFloat(stage.unit)
                    context.fill(Path(ellipseIn: CGRect(x: x + CGFloat(stage.unit) / 2 - 0.7,
                                                       y: y + CGFloat(stage.unit) / 2 - 0.7,
                                                       width: 1.4, height: 1.4)), with: .color(ink.opacity(0.18)))
                    if let mark = status.markers[row * 6 + column] {
                        let unit = CGFloat(stage.unit)
                        var line = Path()
                        if mark & 1 != 0 {
                            line.move(to: CGPoint(x: x + unit * 0.12, y: y + unit * 0.95))
                            line.addLine(to: CGPoint(x: x + unit * 0.88, y: y + unit * 0.95))
                        }
                        if mark & 2 != 0 {
                            line.move(to: CGPoint(x: x + unit * 0.06, y: y + unit * 0.12))
                            line.addLine(to: CGPoint(x: x + unit * 0.06, y: y + unit * 0.88))
                        }
                        context.stroke(line, with: .color(style.guide), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }
            }
            guard !stage.landscape else { return }
            var marks = Path()
            for x in [rect.minX, rect.maxX] {
                for y in [rect.minY, rect.maxY] {
                    marks.move(to: CGPoint(x: x - 5, y: y))
                    marks.addLine(to: CGPoint(x: x + 5, y: y))
                    marks.move(to: CGPoint(x: x, y: y - 5))
                    marks.addLine(to: CGPoint(x: x, y: y + 5))
                }
            }
            context.stroke(marks, with: .color(ink.opacity(0.43)), lineWidth: 0.8)
        }.allowsHitTesting(false).accessibilityHidden(true)

        if let floor = status.floor {
            let size = CGFloat(stage.unit * 0.83)
            Image(systemName: "arrow.down").font(.system(size: min(18, size / 2), weight: .medium))
                .foregroundStyle(style.guide)
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(style.guide.opacity(0.48), style: StrokeStyle(lineWidth: 1, dash: [2, 3])))
                .position(x: CGFloat(stage.left + (Float(status.column) + 0.5) * stage.unit),
                          y: CGFloat(stage.top + (Float(floor) + 0.5) * stage.unit))
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        PlayfieldGestures(piece: {
            guard let play = studio.play, play.canPlay else { return nil }
            return play.run.active?.id
        }, input: studio.input)
        .frame(width: stage.landscape ? CGFloat(stage.width) : rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status.letter.isEmpty ? "Playing field" : "Falling \(status.letter), column \(status.column + 1)")
        .accessibilityValue("\(status.placed) placed")
        .accessibilityIdentifier("playing-field")
        .accessibilityAction(named: Text("Move left")) { studio.input(.left) }
        .accessibilityAction(named: Text("Move right")) { studio.input(.right) }
        .accessibilityAction(named: Text("Drop")) { studio.input(.drop) }
        .accessibilityAction(named: Text("Flip")) { studio.input(.flip) }
        .accessibilityAction(named: Text("Flip backward")) { studio.input(.back) }

        header(stage)
        Text("SCORE").modifier(Ledger(scale: stage.hudScale)).frame(width: 90, alignment: .leading)
            .position(x: CGFloat(stage.stripLeft + 45), y: CGFloat(stage.keys - 29 * stage.hudScale))
            .accessibilityLabel("Score \(status.score.formatted(number))")
            .accessibilityIdentifier("game-score")
        Text("NEXT").modifier(Ledger(scale: stage.hudScale)).frame(width: 68, alignment: .trailing)
            .position(x: CGFloat(stage.stripRight - 34), y: CGFloat(stage.keys - 29 * stage.hudScale))
            .accessibilityLabel("Next \(status.next.map(String.init).joined(separator: ", "))")
            .accessibilityIdentifier("game-next")
        let hintAvailable = studio.challenge && studio.play?.run.hit == false
        HStack(spacing: 4) {
            if studio.showingHint, let run = studio.play?.run {
                Text(run.clue)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.82)
                    .accessibilityIdentifier("daily-clue")
                    .transition(.opacity)
            } else {
                if hintAvailable {
                    Button(action: studio.revealHint) {
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(style.pageAccent)
                            .frame(width: 34, height: 34)
                            .background(style.pageAccent.opacity(0.10), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel("Show daily hint").accessibilityIdentifier("daily-hint")
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                if !status.last.isEmpty {
                    receipt(status).frame(maxWidth: .infinity)
                }
            }
        }
        .frame(width: CGFloat(stage.clueWidth), height: 48)
        .position(x: CGFloat(stage.stripCenter), y: CGFloat(stage.readout))
        .animation(reduced ? nil : .easeInOut(duration: 0.2), value: studio.showingHint)
    }

    @ViewBuilder private func receipt(_ status: Studio.Status) -> some View {
        let visibleWords = status.last.components(separatedBy: " + ").filter(studio.canShowWord)
        if !studio.meaning.isEmpty && studio.canShowWord(status.highlighted) {
            (Text(status.highlighted + "  ").font(style.display(14))
                .foregroundColor(style == .gloss ? Color(rgb: 0xb33215) : ink)
                + Text(studio.meaning).font(.system(size: 13, weight: .medium, design: .rounded)))
                .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.88)
                .accessibilityIdentifier("word-meaning")
                .transition(.opacity)
        } else if !status.last.isEmpty {
            HStack(spacing: 6) {
                Text(studio.play?.receipt?.daily == true ? "DAILY ×2" : "CLEARED").modifier(Ledger())
                HStack(spacing: 5) {
                    if !visibleWords.isEmpty { Text(visibleWords.joined(separator: " + ")).font(style.display(17)) }
                    if status.earned > 0 {
                        Text("+" + status.earned.formatted(number))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.66)
                .foregroundStyle(style == .gloss ? Color(rgb: 0xc73317) : ink)
            }
        }
    }

    private var posterPicker: some View {
        HStack(spacing: 0) {
            ForEach(Poster.allCases, id: \.self) { option in
                Button {
                    studio.poster = option
                    let app = UIApplication.shared
                    let name = option == .gloss ? nil : option.rawValue.capitalized
                    guard app.supportsAlternateIcons, app.alternateIconName != name else { return }
                    changingIcon = true
                    Task { @MainActor in
                        defer { changingIcon = false }
                        do { try await app.setAlternateIconName(name) }
                        catch { iconFailed = true }
                    }
                } label: {
                    Image("dc_" + option.rawValue)
                        .resizable()
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .shadow(color: .black.opacity(0.19), radius: 1.5, y: 1)
                        .padding(3)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(ink, lineWidth: option == style ? 1.5 : 0))
                        .frame(width: 40, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(option.rawValue.capitalized + " poster")
                .accessibilityHint("Changes the game style and Home Screen icon")
                .accessibilityAddTraits(option == style ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
        .disabled(changingIcon)
        .alert("Couldn’t change the app icon", isPresented: $iconFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your style is saved. Tap it again to retry the icon change.")
        }
    }

    private func header(_ stage: Stage) -> some View {
        HStack {
            Color.clear.frame(width: CGFloat(90 * stage.hudScale), height: CGFloat(24 * stage.hudScale)).accessibilityElement().accessibilityLabel("Dropcase")
            Spacer()
            Button { studio.pause() } label: {
                Image(systemName: "pause.fill")
                    .font(.system(size: CGFloat(17 * stage.hudScale)))
                    .frame(width: CGFloat(44 * stage.hudScale), height: CGFloat(44 * stage.hudScale))
                    .contentShape(Rectangle())
            }.accessibilityLabel("Pause")
        }
        // Align the visible pause bars while keeping the full 44-point hit area.
        .padding(.leading, CGFloat(stage.headerInset))
        .padding(.trailing, stage.landscape ? 0 : CGFloat(stage.headerInset))
        .frame(width: CGFloat(stage.width))
        .position(x: CGFloat(stage.width / 2), y: CGFloat(stage.headerY))
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func overlay(_ stage: Stage) -> some View {
        switch studio.screen {
        case .loading:
            ProgressView().tint(ink).position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height / 2))
        case .splash:
            home(stage)
        case .rankings:
            RankingsPage(gameCenter: gameCenter, poster: style, round: studio.scoreToPost, back: studio.closeHelp) {
                gameCenter.scheduleCloudSave(for: studio)
            }
        case .words:
            if let lexicon = studio.lexicon {
                WordsPage(poster: style, found: studio.play?.run.found ?? [], collected: studio.collected, dictionary: lexicon.words,
                          hiddenWords: studio.hiddenWords,
                          glossary: studio.glossary, back: studio.closeHelp)
            }
        case .pause:
            pauseMenu(stage)
            if studio.play != nil { homeButton(confirm: true) }
        case .over:
            results(stage)
            homeButton(confirm: studio.status.score > 0 && UserDefaults.standard.string(forKey: "postedRound") != studio.play?.run.roundID)
        case .info, .help:
            if let guide = studio.guide, let renderer = studio.renderer {
                GuidePage(studio: studio, guide: guide) {
                    MetalStage(renderer: renderer, suspended: scenePhase != .active)
                }
            }
        case .error:
            VStack(spacing: 10) {
                Text("Dropcase couldn’t load").font(.title2.bold())
                Text(studio.error).font(.footnote)
            }.padding(22).position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height / 2))
        default: EmptyView()
        }
    }

    private func homeButton(confirm: Bool) -> some View {
        Button {
            if confirm { confirmingExit = true } else { studio.returnHome() }
        } label: {
            Image(systemName: "house.fill").font(.title3)
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Home")
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func results(_ stage: Stage) -> some View {
        let run = studio.play?.run
        let w = min(CGFloat(stage.width) - 40, 346)
        let x = CGFloat(stage.width / 2)
        let h = CGFloat(stage.height)
        let retry = min(h * 0.65, h - 169)
        let canPost = studio.status.score > 0 && UserDefaults.standard.string(forKey: "postedRound") != run?.roundID
        return ZStack {
            VStack(spacing: 6) {
                if studio.challenge {
                    HStack(spacing: 5) {
                        MenuArt(name: "star").frame(width: 24, height: 24)
                        Text("DAILY CHALLENGE").modifier(Ledger())
                    }
                }
                Text(studio.challenge ? (run?.hit == true ? "You found " : "The word was ") + (run?.target ?? "") : "Game over")
                    .font(style.display(30)).lineLimit(1).minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
            }.frame(width: w).position(x: x, y: h * 0.14)
            Color.clear.frame(width: 140, height: 45)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Final score \(studio.status.score.formatted(number))")
                .position(x: x, y: h * 0.34)
            HStack(spacing: 0) {
                stat("Words", studio.status.count.formatted(number)).frame(maxWidth: .infinity)
                Divider()
                stat("Level", studio.status.level.formatted(number)).frame(maxWidth: .infinity)
                Divider()
                stat("Best", studio.best.formatted(number)).frame(maxWidth: .infinity)
            }.frame(width: w, height: 40).lineLimit(1).minimumScaleFactor(0.7)
                .position(x: x, y: h * 0.52)
            primary(studio.challenge ? "Retry daily" : "Play again", width: w, action: studio.start)
                .modifier(MenuArrival(delay: 0.12)).position(x: x, y: retry)
            Button(studio.challenge ? "Play regular game" : "Daily Challenge") {
                studio.begin(challenge: !studio.challenge)
            }.font(style.display(17)).buttonStyle(.plain).frame(minHeight: 44)
                .position(x: x, y: retry + 60)
            HStack(spacing: 12) {
                Button(action: studio.words) { menuLabel("Words", "book") }
                Button(action: studio.rankings) { menuLabel(canPost ? "Post score" : "Rankings", "cup") }
            }.buttonStyle(SecondaryKey(poster: style)).frame(width: w, height: 46)
                .modifier(MenuArrival(delay: 0.2)).position(x: x, y: h - 47)
        }
    }

    private func home(_ stage: Stage) -> some View {
        let layout = stage.home
        let w = CGFloat(layout.menuWidth)
        let height = CGFloat(stage.height)
        let card = CGFloat(layout.dailyHeight)
        return ZStack {
            Text(style == .punch ? "MAKE WORDS FROM FALLING LETTERS." : "Make words from falling letters.")
                .font(style.display(21))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .frame(width: w, height: CGFloat(HomeLayout.subtitleHeight))
                .position(x: w/2, y: CGFloat(layout.subtitleY))
            primary("Play", width: w, action: studio.start)
                .modifier(MenuArrival(delay: 0.08))
                .position(x: w/2, y: CGFloat(layout.playY))
            if let config = RankingsConfig.shared {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Button { studio.begin(challenge: true) } label: {
                        HStack(spacing: 9) {
                            StarIcon()
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text("Daily Challenge").font(style.display(21))
                                        .lineLimit(1).minimumScaleFactor(0.72)
                                    Text("×2").font(style.display(17)).foregroundStyle(.white)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color(rgb: 0xd83c17), in: Capsule())
                                        .rotationEffect(.degrees(8))
                                }
                                Text(config.clue(RankingsConfig.day))
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .lineLimit(2).minimumScaleFactor(0.82)
                                    .multilineTextAlignment(.leading)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(.horizontal, 12).frame(width: w, height: card)
                    }.buttonStyle(ChallengeKey(poster: style)).accessibilityIdentifier("daily-challenge")
                }.frame(width: w, height: card)
                    .modifier(MenuArrival(delay: 0.15))
                    .position(x: w/2, y: CGFloat(layout.dailyY))
            }
            HStack(spacing: 12) {
                Button(action: studio.rankings) { menuLabel("Rankings", "cup") }
                Button(action: studio.settings) { menuLabel("Settings", "gear") }
            }.buttonStyle(SecondaryKey(poster: style))
                .frame(width: w, height: 46)
                .modifier(MenuArrival(delay: 0.22))
                .position(x: w/2, y: CGFloat(layout.footerY))
        }.frame(width: w, height: height)
            .position(x: CGFloat(stage.width/2), y: height/2)
    }

    private func menuLabel(_ title: String, _ icon: String, stacked: Bool = false) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 6))
        let size: CGFloat = stacked ? 28 : 24
        return layout {
            MenuArt(name: icon).frame(width: size, height: size)
                .rotationEffect(.degrees(stacked && icon != "info" ? (icon == "book" ? 7 : -8) : 0))
            Text(title)
        }.accessibilityElement(children: .ignore).accessibilityLabel(title)
    }

    @ViewBuilder
    private func pauseMenu(_ stage: Stage) -> some View {
        let x = CGFloat(stage.width / 2)
        let h = CGFloat(stage.height)
        let width = min(340, CGFloat(stage.width) - 48)
        let progress = studio.status.level >= 12 ? 5 : studio.status.count % 5
        if studio.play == nil {
            HStack(spacing: 46) {
                stat("Best", studio.best.formatted(number))
                stat("Words", studio.collected.count.formatted(number))
            }.position(x: x, y: h * 0.36)
        } else {
            HStack(spacing: 6) {
                Text("LEVEL \(studio.status.level)").modifier(Ledger()).padding(.trailing, 4)
                ForEach(0..<5, id: \.self) { i in
                    Capsule().fill(i < progress ? style.key : ink.opacity(0.18)).frame(width: 15, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Paused, level \(studio.status.level), \(progress) of 5 words")
            .position(x: x, y: h * 0.065)
            HStack {
                stat("Score", studio.status.score.formatted(number))
                Spacer()
                stat("Words", studio.status.count.formatted(number))
                Spacer()
                stat("Best", studio.best.formatted(number))
            }.lineLimit(1).minimumScaleFactor(0.7).frame(width: width * 0.87).position(x: x, y: h * 0.36)
        }
        let row = min(74, max(52, h * 0.09))
        let settings = studio.play == nil
        let actionHeight: CGFloat = settings ? 54 : 56
        let actionTop = h - 24 - actionHeight
        let actionY = actionTop + actionHeight / 2
        let statsBottom = h * 0.36 + 24
        let spacing = (actionTop - statsBottom - 2 * row - 64) / 3
        let panelY = statsBottom + spacing + row
        let linksY = actionTop - spacing - 32
        let panel = RoundedRectangle(cornerRadius: min(24, style.radius), style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: width < 300 ? 12 : 22) {
                Toggle("Sound", isOn: $studio.soundEnabled)
                Toggle("Haptics", isOn: $studio.haptics)
            }
            .toggleStyle(.switch).tint(style == .relief ? Color(rgb: 0x23757b) : style.key)
            .frame(height: row)
            Rectangle().fill(ink.opacity(0.13)).frame(height: 1)
            HStack {
                Text(UIApplication.shared.supportsAlternateIcons ? "Style & icon" : "Style")
                Spacer()
                posterPicker
            }.frame(height: row)
        }
        .font(style.display(16)).lineLimit(1).minimumScaleFactor(0.78)
        .padding(.horizontal, width < 300 ? 12 : 18)
        .frame(width: width)
        .background(panel.fill(Color.white.opacity(style == .punch ? 0.19 : 0.65))
            .shadow(color: ink.opacity(0.08), radius: 0, y: 3))
        .overlay(panel.strokeBorder(ink.opacity(0.10)))
        .position(x: x, y: panelY)
        let third = (width - 20) / 3
        HStack(spacing: 10) {
            Button { studio.help() } label: { menuLabel("How to play", "help", stacked: true) }.frame(width: third)
            Button(action: studio.words) { menuLabel("Words", "book", stacked: true) }.frame(width: third)
            Button { studio.help(info: true) } label: { menuLabel("Info", "info", stacked: true) }.frame(width: third)
        }
        .buttonStyle(SecondaryKey(poster: style, stacked: true))
        .frame(width: width).position(x: x, y: linksY)
        if settings {
            primary("Done", width: width, action: studio.resume).position(x: x, y: actionY)
        } else {
            HStack(spacing: 13) {
                Button(action: studio.resume) {
                    Label("Resume", systemImage: "play.fill")
                        .font(style.display(22))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(style.key, in: RoundedRectangle(cornerRadius: style.radius))
                }.buttonStyle(KeyStyle(shadow: style == .gloss ? Color(rgb: 0xb33817) : ink, poster: style))
                Button(action: studio.start) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 22, weight: .bold)).foregroundStyle(style.paper)
                        .frame(width: 56, height: 56).background(ink, in: RoundedRectangle(cornerRadius: style.radius))
                }.accessibilityLabel("Start over").buttonStyle(KeyStyle(shadow: ink.opacity(0.3), poster: style))
            }.frame(width: width).position(x: x, y: actionY)
        }
    }

    private func primary(_ label: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(style.display(21))
                .padding(.horizontal, 31).frame(minWidth: width, minHeight: 54)
                .background(style.key, in: RoundedRectangle(cornerRadius: style.radius))
        }.buttonStyle(KeyStyle(shadow: style == .gloss ? Color(rgb: 0xb33817) : ink, poster: style))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label.uppercased()).modifier(Ledger())
            Text(value).font(style.display(20))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Ledger: ViewModifier {
    var scale: Float = 1
    func body(content: Content) -> some View {
        content.font(.system(size: CGFloat(10 * scale), weight: .semibold, design: .monospaced)).tracking(1)
    }
}

struct SecondaryKey: ButtonStyle {
    let poster: Poster

    var stacked = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: min(poster.radius, 18), style: .continuous)
        let edge = poster == .gloss ? Color(rgb: 0xd5c8b4) : poster == .relief ? Color(rgb: 0xaebfc9) : poster.ink
        let face = poster == .gloss ? Color(rgb: 0xfff6e4) : poster == .relief ? Color(rgb: 0xe8eef2) : Color(rgb: 0xffdf73)
        return configuration.label
            .font(poster.display(stacked ? 15 : 16))
            .foregroundStyle(poster.ink)
            .lineLimit(1).minimumScaleFactor(0.77)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: stacked ? 64 : 46)
            .background(shape.fill(LinearGradient(colors: [poster == .punch ? face : .white, face], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(edge, lineWidth: 1))
            .background(shape.fill(edge).offset(x: poster == .punch && !pressed ? -3 : 0, y: pressed ? 0 : 3))
            .contentShape(shape)
            .scaleEffect(pressed && !reduced ? 0.96 : 1)
            .offset(y: pressed && !reduced ? 3 : 0)
            .animation(reduced ? nil : .spring(duration: pressed ? 0.12 : 0.32, bounce: pressed ? 0 : 0.38), value: pressed)
    }
}

private struct PlasticFinish: View {
    private static let coat = UIImage(named: "plastic")?.cgImage

    var body: some View {
        GeometryReader { geometry in
            if let coat = Self.coat {
                let radius = min(geometry.size.height, geometry.size.width) / 2
                let scale = 96 / max(1, radius)
                Image(decorative: coat, scale: scale)
                    .resizable(capInsets: EdgeInsets(top: 0, leading: radius, bottom: 0, trailing: radius))
            }
        }.allowsHitTesting(false)
    }
}

private struct KeyStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    var shadow: Color
    var poster: Poster

    func makeBody(configuration: Configuration) -> some View {
        let gloss = poster == .gloss
        configuration.label
            .overlay { if gloss { PlasticFinish() } }
            .compositingGroup()
            .shadow(color: gloss ? .black.opacity(configuration.isPressed ? 0.07 : 0.19) : .clear,
                    radius: 5, y: 6)
            .shadow(color: configuration.isPressed ? .clear : shadow, radius: 0, x: poster == .gloss ? 0 : -3, y: 3)
            .offset(y: configuration.isPressed ? 2 : 0)
            .scaleEffect(x: gloss && configuration.isPressed ? 1.02 : 1, y: gloss && configuration.isPressed ? 0.91 : 1)
            .animation(gloss && !reduced ? .spring(duration: 0.31, bounce: 0.44) : nil, value: configuration.isPressed)
    }
}

private struct StarIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        MenuArt(name: "star").frame(width: 60, height: 60)
            .shadow(color: .orange.opacity(0.24), radius: 3, y: 4)
            .phaseAnimator(reduced ? [false] : [false, true]) { star, up in
                star.rotationEffect(.degrees(up ? 4 : -9)).offset(y: up ? -3 : 1)
            } animation: { _ in .easeInOut(duration: 1.45) }
    }
}

private struct ChallengeKey: ButtonStyle {
    let poster: Poster
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: poster == .gloss ? 24 : 6, style: .continuous)
        let edge = poster == .relief ? Color(rgb: 0x80bdb6) : Color(rgb: 0xe4a02a)
        let base = poster == .relief ? Color(rgb: 0xd4f4ed) : Color(rgb: 0xffdf88)
        configuration.label.foregroundStyle(poster.ink)
            .background(LinearGradient(colors: [.white.opacity(0.78), base], startPoint: .top, endPoint: .bottom).background(base).clipShape(shape))
            .overlay(shape.strokeBorder(edge, lineWidth: 1.5))
            .compositingGroup()
            .shadow(color: edge, radius: 0, y: configuration.isPressed ? 0 : 4)
            .shadow(color: edge.opacity(0.18), radius: 4, y: 6)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(reduced ? nil : .spring(duration: 0.32, bounce: 0.4), value: configuration.isPressed)
    }
}

struct MenuArt: View {
    let name: String
    private static let images = Dictionary(uniqueKeysWithValues: ["star", "gear", "cup", "help", "book", "info"].map {
        ($0, UIImage(named: "menu-" + $0 + ".png") ?? UIImage())
    })

    var body: some View {
        if let image = Self.images[name] {
            Image(uiImage: image).renderingMode(.original).resizable().accessibilityHidden(true)
        }
    }
}

private struct MenuArrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var entered = false
    let delay: Double

    func body(content: Content) -> some View {
        content.opacity(entered || reduced ? 1 : 0)
            .offset(y: entered || reduced ? 0 : 12)
            .onAppear {
                withAnimation(.spring(duration: 0.5, bounce: 0.22).delay(delay)) { entered = true }
            }
    }
}
