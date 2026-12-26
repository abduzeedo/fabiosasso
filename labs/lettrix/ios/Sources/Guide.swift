import SwiftUI

struct Guide: Decodable {
    struct Entry: Decodable {
        let title, body: String
        let tab, keys: String?
    }
    let lessons, bonuses, levels: [Entry]

    static func load() throws -> Guide {
        guard let url = Bundle.main.url(forResource: "guide", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(Guide.self, from: Data(contentsOf: url))
    }

    // A local three-glyph stage. The tutorial never sends input to the round.
    static func example(_ lesson: Int, _ age: Float, _ stage: Stage) -> [PointLetter] {
        let t = age.truncatingRemainder(dividingBy: 3)
        let unit = min(stage.width / 4.6, stage.height / 3.5)
        let p = clamp((t - 0.53) / 0.46)
        let ease = p * p * (3 - 2 * p)
        let bounce = clamp((t - 0.99) / 0.42)
        let hop = sin(bounce * .pi) * (1 - bounce)
        return Array("CAT").enumerated().compactMap { i, ch in
            let active = i == 2
            let pop = lesson == 3 ? clamp((t - 1.84 - Float(i) * 0.075) / 0.36) : 0
            if pop >= 1 { return nil }
            let slide = active && lesson == 0
            let flip = active && lesson == 1
            let drop = active && lesson >= 2
            let x = slide ? ease : Float(i - 1)
            var y: Float = active ? -0.72 : 0.72
            if drop { y += 1.44 * p * p - 0.34 * hop }
            let pulse = sin(pop * .pi)
            let squash: Float = drop ? 0.17 * sin(bounce * 4 * .pi) * (1 - bounce) : 0
            var pose = LetterPose(letter: slide || (flip && p < 0.5) ? "X" : ch,
                                  x: stage.width / 2 + x * unit,
                                  y: stage.height / 2 + (y - 0.32 * pulse) * unit)
            pose.scale = min(1, t * 4, (3 - t) * 4) * (1 + 0.21 * pulse - pop * pop)
            pose.sx = 1 + squash
            pose.sy = 1 - squash
            pose.rx = -pop * 1.6
            pose.ry = flip ? (ease - (p < 0.5 ? 0 : 1)) * .pi : 0
            pose.roll = active ? -0.16 * sin(.pi * p) : 0
            pose.orange = active || (lesson == 3 && t >= 1)
            return PointLetter(pose: pose, unit: unit)
        }
    }
}

struct PageTitle: View {
    let poster: Poster
    let title: String
    var body: some View {
        Text(title).textCase(poster == .punch ? .uppercase : nil)
            .font(poster.display(56)).lineLimit(1).minimumScaleFactor(0.65)
            .foregroundStyle(poster == .punch ? poster.key : poster.ink)
            .shadow(color: poster == .punch ? poster.ink : .clear, radius: 0, x: -3, y: 3)
            .accessibilityAddTraits(.isHeader).padding(.bottom, 14)
    }
}

extension Poster {
    var pageAccent: Color { self == .gloss ? Color(rgb: 0xb33215) : self == .relief ? Color(rgb: 0x226970) : ink }
}

struct PageTabs: View {
    let poster: Poster
    let labels: [String]
    let selected: Int
    let select: (Int) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { i in
                Button { select(i) } label: {
                    Text(labels[i]).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(selected == i ? poster.pageAccent : poster.ink.opacity(0.18))
                                .frame(height: selected == i ? 3 : 1)
                        }.contentShape(Rectangle())
                }.accessibilityAddTraits(i == selected ? .isSelected : [])
            }
        }.font(poster.display(17)).buttonStyle(.plain)
    }
}

struct GuidePage<Example: View>: View {
    @ObservedObject var studio: Studio
    let guide: Guide
    @ViewBuilder let example: () -> Example
    private var poster: Poster { studio.poster }
    private var help: Bool { studio.screen == .help }
    private var labels: [String] { help ? guide.lessons.compactMap(\.tab) : ["Points", "Bonuses", "Levels"] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: studio.closeHelp) { Label("Back", systemImage: "chevron.left").frame(minHeight: 44) }
                Spacer()
                if help { Button("Replay") { studio.selectLesson(studio.lesson) }.frame(minHeight: 44) }
            }.font(poster.display(17)).buttonStyle(.plain)
            PageTitle(poster: poster, title: help ? "How to play" : "Info")
            PageTabs(poster: poster, labels: labels, selected: studio.lesson, select: studio.selectLesson)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if help {
                        example().frame(maxWidth: .infinity).aspectRatio(4.6 / 3.5, contentMode: .fit)
                            .frame(maxHeight: 294).allowsHitTesting(false).accessibilityHidden(true)
                        entry(guide.lessons[studio.lesson])
                        let last = studio.lesson == labels.count - 1
                        Button(last ? "Got it" : "Next   →") {
                            if last { studio.closeHelp() } else { studio.selectLesson(studio.lesson + 1) }
                        }.font(poster.display(21)).buttonStyle(.plain).frame(minHeight: 54)
                    } else if studio.lesson == 0 {
                        row("Score  \(studio.status.score.formatted())", "Level  \(studio.status.level)")
                        ForEach(3...10, id: \.self) { n in
                            row("\(n) letters", "\(Round.points[n].formatted()) pts")
                        }
                    } else {
                        ForEach(studio.lesson == 1 ? guide.bonuses : guide.levels, id: \.title) { entry($0) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.id(studio.lesson)
        }.padding(.horizontal, 24).frame(maxWidth: 540, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity).background(poster.paper.ignoresSafeArea())
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).foregroundStyle(poster.pageAccent)
        }.font(poster.display(20)).frame(minHeight: 52)
            .overlay(alignment: .bottom) { Divider() }
    }

    private func entry(_ item: Guide.Entry) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(item.title).font(poster.display(help ? 32 : 24)).foregroundStyle(poster.pageAccent)
            Text(item.body).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Divider() }
    }
}
