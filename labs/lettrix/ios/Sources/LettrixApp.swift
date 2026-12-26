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

struct Stage {
    let width: Float
    let height: Float
    let unit: Float
    let left: Float
    let top: Float
    let readout: Float
    let keys: Float
    let stripWidth: Float

    init(_ size: CGSize) {
        width = Float(size.width)
        height = Float(size.height)
        unit = max(1, min((width - 44) / 6, (height - 184) / 10, 65))
        left = (width - 6 * unit) / 2
        top = 46 + max(0, height - 184 - 10 * unit) * 0.42
        keys = height - 24 - 20
        readout = keys - 66
        stripWidth = min(440, width - 36)
    }

    var board: CGRect {
        CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(unit * 6), height: CGFloat(unit * 10))
    }

    var stripLeft: Float { (width - stripWidth) / 2 }
    var scoreWidth: Float { stripWidth * 0.60 }
    var nextX: Float { stripLeft + stripWidth - 1.8 * min(35, stripWidth * 0.092) }
}

@MainActor
final class Studio: ObservableObject {
    enum Screen { case loading, splash, game, pause, over, help, info, words, error }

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
            renderer?.poster = poster
            UserDefaults.standard.set(poster.rawValue, forKey: "poster")
            if screen == .splash || screen == .pause { sceneTime = 0 }
        }
    }
    @Published private(set) var screen = Screen.loading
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
    private(set) var collected = Set(UserDefaults.standard.stringArray(forKey: "collection") ?? [])
    @Published private(set) var meaning = ""
    private var noteStart: Float = 0
    private var returnTo = Screen.splash
    private var lexicon: Lexicon?
    private(set) var play: Play?
    private var sceneTime: Float = 0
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

    func start() {
        guard let lexicon else { return }
        let round = Play(lexicon: lexicon)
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
        status = Status()
        sceneTime = 0
        renderer?.resetClock()
        screen = .game
    }

    func pause() {
        guard screen == .game else { return }
        play?.paused = true
        sceneTime = 0
        screen = .pause
    }

    func resume() {
        guard play != nil else { return }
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

    func help(info: Bool = false) {
        selectLesson(0)
        returnTo = screen
        play?.paused = true
        screen = info ? .info : .help
    }

    func words() {
        returnTo = screen
        screen = .words
    }

    func closeHelp() {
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
                              column: active?.column ?? 2,
                              placed: round.board.reduce(0) { $0 + ($1 == nil ? 0 : 1) },
                              markers: play.markers)
        if play.canPlay, let active, Float(round.floor(active.column)) - active.y >= 0.68 {
            incoming.floor = round.floor(active.column)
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
            let unit = min(stage.width / 6.85, 97)
            return catalog.title.enumerated().compactMap { index, item in
                guard let letter = item.letter.first else { return nil }
                let progress = reduced ? 1 : clamp((sceneTime - Float(index) * 0.028) / 0.42)
                let lift = sin(progress * .pi) * (1 - progress)
                let x = stage.width / 2 + (item.x - 2.5) * unit
                let y = stage.height * 0.41 + (item.y - 0.45 - 0.34 * (1 - ease(progress))) * unit
                var pose = LetterPose(letter: letter, x: x, y: y, scale: 0.78 + 0.22 * ease(progress),
                                      sx: item.sx, sy: item.sy, rx: lift * 0.55, ry: -lift * 0.28,
                                      roll: item.rz, lift: lift * 0.23)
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
            let logoUnit: Float = 15
            for item in catalog.title {
                guard let letter = item.letter.first else { continue }
                let pose = LetterPose(letter: letter, x: 17 + (item.x + 0.5) * logoUnit,
                                      y: 20 + (item.y - 0.45) * logoUnit,
                                      sx: item.sx, sy: item.sy, roll: item.rz)
                letters.append(PointLetter(pose: pose, unit: logoUnit))
            }
            let scoreSize = min(37, max(28, stage.unit * 0.58))
            let scoreLetters = typeset(play.displayScore.formatted(number), width: stage.scoreWidth, unit: scoreSize,
                                       x: stage.stripLeft, y: stage.keys, centered: false, catalog: catalog)
            letters += scoreLetters.enumerated().map { index, item in
                var digit = item
                let bounce = play.scoreBounce(digit: index)
                digit.pose.y += (bounce.squash * 0.28 - bounce.lift) * digit.unit
                digit.pose.rx += bounce.lift * 0.8
                digit.pose.lift += bounce.lift * 0.85
                digit.pose.sx *= 1 + bounce.squash * 0.35
                digit.pose.sy *= 1 + bounce.lift * 0.16 - bounce.squash
                return digit
            }
            if let transfer = play.transfer, let first = scoreLetters.first, let last = scoreLetters.last {
                let target = SIMD2((first.pose.x + last.pose.x) / 2, stage.keys)
                letters += pointsInFlight(transfer, at: play.time, stage: stage, target: target, catalog: catalog)
            }
            let nextSize = min(35, stage.stripWidth * 0.092)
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
        case .pause: return interlude("PAUSED", stage: stage, catalog: catalog)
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

    private func interlude(_ text: String, stage: Stage, catalog: GlyphCatalog) -> [PointLetter] {
        let paused = text == "PAUSED"
        let width = paused ? min(stage.width * 0.83, stage.height * 0.52, 500) : min(stage.width - 52, 510)
        return typeset(text, width: width, unit: 128, x: stage.width / 2,
                y: stage.height * (paused ? 0.21 : 0.34), centered: true, catalog: catalog).enumerated().map { index, item in
            var sprite = item
            if paused {
                let offset = Float(index) - 2.5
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
        let density = min(traitCollection.displayScale, 2, sqrt(1_080_000 / area))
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
struct LettrixApp: App {
    init() {
        for style in Poster.allCases {
            if let url = Bundle.main.url(forResource: style.rawValue, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    var body: some Scene {
        WindowGroup { LettrixView().preferredColorScheme(.light) }
    }
}

struct LettrixView: View {
    private static let draftingPlate = Bundle.main.path(forResource: "relief-grid", ofType: "png")
        .flatMap { UIImage(contentsOfFile: $0)?.cgImage }

    @StateObject private var studio = Studio()
    private var style: Poster { studio.poster }
    private var ink: Color { style.ink }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { geometry in
            let stage = Stage(geometry.size)
            ZStack {
                style.paper.ignoresSafeArea()
                if style == .relief, let plate = Self.draftingPlate {
                    Image(decorative: plate, scale: 3).resizable()
                        .frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if studio.screen == .game { playing(stage) }
                if studio.screen != .help && studio.screen != .info, let renderer = studio.renderer {
                    MetalStage(renderer: renderer, suspended: scenePhase != .active || studio.screen == .words)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if studio.screen != .game {
                    overlay(stage)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .foregroundStyle(ink)
            .focusable()
            .focusEffectDisabled()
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
        .ignoresSafeArea(.container, edges: studio.screen == .game ? .bottom : [])
        .task {
            studio.reduced = reduced
            await studio.load()
        }
        .onChange(of: scenePhase == .active && !reduced && (studio.screen == .splash || studio.screen == .game), initial: true) { _, enabled in
            studio.wobble.enable(enabled)
        }
        .onDisappear { studio.wobble.enable(false) }
        .onChange(of: reduced) { _, value in studio.reduced = value }
        .onChange(of: scenePhase) { _, value in if value != .active { studio.pause() } }
    }

    @ViewBuilder
    private func playing(_ stage: Stage) -> some View {
        let status = studio.status
        let rect = stage.board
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
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status.letter.isEmpty ? "Playing field" : "Falling \(status.letter), column \(status.column + 1)")
        .accessibilityValue("\(status.placed) placed")
        .accessibilityIdentifier("playing-field")
        .accessibilityAction(named: Text("Flip")) { studio.input(.flip) }
        .accessibilityAction(named: Text("Flip backward")) { studio.input(.back) }

        header(stage)
        Text("SCORE").modifier(Ledger()).frame(width: 90, alignment: .leading)
            .position(x: CGFloat(stage.stripLeft + 45), y: CGFloat(stage.keys - 29))
            .accessibilityLabel("Score \(status.score.formatted(number))")
            .accessibilityIdentifier("game-score")
        Text("NEXT").modifier(Ledger()).frame(width: 68, alignment: .trailing)
            .position(x: CGFloat(stage.width - stage.stripLeft - 34), y: CGFloat(stage.keys - 29))
            .accessibilityLabel("Next \(status.next.map(String.init).joined(separator: ", "))")
        if !studio.meaning.isEmpty {
            (Text(status.highlighted + "  ").font(style.display(14))
                .foregroundColor(style == .gloss ? Color(rgb: 0xb33215) : ink)
                + Text(studio.meaning).font(.system(size: 13, weight: .medium, design: .rounded)))
                .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.88)
                .frame(width: CGFloat(stage.stripWidth), height: 48)
                .position(x: CGFloat(stage.width / 2), y: CGFloat(stage.readout))
                .accessibilityIdentifier("word-meaning")
                .transition(.opacity)
        } else if !status.last.isEmpty {
            HStack(spacing: 6) {
                Text("CLEARED").modifier(Ledger())
                HStack(spacing: 5) {
                    Text(status.last).font(style.display(17))
                    if status.earned > 0 {
                        Text("+" + status.earned.formatted(number))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.66)
                .foregroundStyle(style == .gloss ? Color(rgb: 0xc73317) : ink)
            }
            .frame(width: CGFloat(stage.stripWidth))
            .position(x: CGFloat(stage.width / 2), y: CGFloat(stage.readout - 5))
        }
    }

    private var posterPicker: some View {
        HStack(spacing: 0) {
            ForEach(Poster.allCases, id: \.self) { option in
                Button { studio.poster = option } label: {
                    Text("A")
                        .font(option.display(22))
                        .scaleEffect(x: option == .punch ? 0.74 : 1, y: option == .punch ? 1.12 : 1)
                        .foregroundStyle(option == .punch ? option.key : option == .relief ? .white : .black)
                        .rotationEffect(.degrees(option == .gloss ? -8 : 0))
                        .shadow(color: .black.opacity(option == .punch ? 1 : 0.32), radius: option == .punch ? 0 : 1,
                                x: option == .gloss ? 1 : -2, y: 2)
                        .frame(width: 29, height: 29)
                        .background(option.paper, in: RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.19), radius: 1.5, y: 1)
                        .padding(3)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(ink, lineWidth: option == style ? 1.5 : 0))
                        .frame(width: 40, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(option.rawValue.capitalized + " poster")
                .accessibilityAddTraits(option == style ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
    }

    private func header(_ stage: Stage) -> some View {
        HStack {
            Color.clear.frame(width: 90, height: 24).accessibilityElement().accessibilityLabel("Lettrix")
            Spacer()
            Button { studio.pause() } label: {
                Image(systemName: "pause.fill").frame(width: 44, height: 44)
            }.accessibilityLabel("Pause")
        }
        .padding(.horizontal, stage.width < 350 ? 8 : 17)
        .frame(width: CGFloat(stage.width))
        .position(x: CGFloat(stage.width / 2), y: 20)
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func overlay(_ stage: Stage) -> some View {
        switch studio.screen {
        case .loading:
            ProgressView().tint(ink).position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height / 2))
        case .splash:
            VStack(spacing: 20) {
                Text("Make words from falling letters").modifier(Ledger())
                primary("Play", icon: "arrow.right", action: studio.start)
            }.position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height * 0.58))
        case .words:
            if let run = studio.play?.run {
                WordsPage(poster: style, found: run.found, collected: studio.collected, dictionary: run.lexicon.words,
                          glossary: studio.glossary, back: studio.closeHelp)
            }
        case .pause:
            pauseMenu(stage)
        case .over:
            Text("Game over").font(style.display(26))
                .accessibilityAddTraits(.isHeader)
                .position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height * 0.19))
            Color.clear.frame(width: 140, height: 45)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Final score \(studio.status.score.formatted(number))")
                .position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height * 0.34))
            VStack(spacing: stage.height < 670 ? 9 : 17) {
                HStack(spacing: 23) {
                    stat("Words", studio.status.count.formatted(number))
                    stat("Level", studio.status.level.formatted(number))
                    stat("Best", studio.best.formatted(number))
                }
                primary("Play again", icon: "arrow.counterclockwise", action: studio.start)
                Button("Words", action: studio.words).buttonStyle(SecondaryKey(poster: style)).frame(width: 175)
            }.position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height * 0.61))
        case .info, .help:
            if let guide = studio.guide, let renderer = studio.renderer {
                GuidePage(studio: studio, guide: guide) {
                    MetalStage(renderer: renderer, suspended: scenePhase != .active)
                }
            }
        case .error:
            VStack(spacing: 10) {
                Text("Lettrix couldn’t load").font(.title2.bold())
                Text(studio.error).font(.footnote)
            }.padding(22).position(x: CGFloat(stage.width / 2), y: CGFloat(stage.height / 2))
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func pauseMenu(_ stage: Stage) -> some View {
        let x = CGFloat(stage.width / 2)
        let h = CGFloat(stage.height)
        let width = min(340, CGFloat(stage.width) - 48)
        let progress = studio.status.level >= 12 ? 5 : studio.status.count % 5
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
        }.frame(width: width).position(x: x, y: h * 0.49)
        HStack(spacing: 24) {
            Toggle("Sound", isOn: $studio.soundEnabled)
            Toggle("Haptics", isOn: $studio.haptics)
        }.font(style.display(16))
            .toggleStyle(.switch).tint(style == .relief ? Color(rgb: 0x23757b) : style.key)
            .frame(width: width).position(x: x, y: h * 0.62)
        HStack {
            Text("Style").font(style.display(16))
            Spacer()
            posterPicker
        }.frame(width: width).position(x: x, y: h * 0.745)
        HStack(spacing: 10) {
            Button("How to play") { studio.help() }.frame(width: (width - 20) * 0.42)
            Button("Words", action: studio.words).frame(width: (width - 20) * 0.32)
            Button("Info") { studio.help(info: true) }.frame(width: (width - 20) * 0.26)
        }
        .buttonStyle(SecondaryKey(poster: style))
        .frame(width: width).position(x: x, y: h * 0.88)
    }

    private func primary(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(style.display(21))
                .padding(.horizontal, 31).frame(minHeight: 48)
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
    func body(content: Content) -> some View {
        content.font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1)
    }
}

private struct SecondaryKey: ButtonStyle {
    let poster: Poster

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(poster.radius, 12), style: .continuous)
        configuration.label
            .font(poster.display(16))
            .foregroundStyle(poster.ink)
            .lineLimit(1).minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(shape.fill(poster.ink.opacity(configuration.isPressed ? 0.13 : 0.035)))
            .overlay(shape.strokeBorder(poster.ink.opacity(configuration.isPressed ? 0.65 : 0.28)))
            .contentShape(shape)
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
