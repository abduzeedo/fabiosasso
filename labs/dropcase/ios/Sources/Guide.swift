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
        let t = age
        let unit = min(stage.width / 4.6, stage.height / 3.5)
        let p = lesson == 0 ? 0 : clamp(t / 0.24)
        let ease = p * p * (3 - 2 * p)
        let bounce = clamp((t - 0.24) / 0.36)
        let hop = sin(bounce * .pi) * (1 - bounce)
        return Array("CAT").enumerated().compactMap { i, ch in
            let active = i == 2
            let pop = lesson == 3 ? clamp((t - 0.62 - Float(i) * 0.06) / 0.36) : 0

            let slide = active && lesson <= 1
            let flip = active && lesson == 2
            let drop = active && lesson == 3
            let x = slide ? ease : Float(i - 1)
            var y: Float = active ? -0.72 : 0.72
            if drop { y += 1.44 * p * p - 0.34 * hop }
            let pulse = sin(pop * .pi)
            let squash: Float = drop ? 0.17 * sin(bounce * 4 * .pi) * (1 - bounce) : 0
            var pose = LetterPose(letter: slide || (flip && p < 0.5) ? "X" : ch,
                                  x: stage.width / 2 + x * unit,
                                  y: stage.height / 2 + (y - 0.32 * pulse) * unit)
            pose.scale = 1 + 0.24 * pulse - 0.46 * pulse * pulse * pulse * pulse
            pose.sx = 1 + squash
            pose.sy = 1 - squash
            pose.rx = -pulse * 0.4
            pose.ry = flip ? (ease - (p < 0.5 ? 0 : 1)) * .pi : 0
            pose.roll = active ? -0.16 * sin(.pi * p) : 0
            pose.orange = active || (lesson == 3 && t >= 0.24)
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
    @State private var privacy = false
    private var help: Bool { studio.screen == .help }
    private var labels: [String] { help ? guide.lessons.compactMap(\.tab) : ["Points", "Bonuses", "Levels"] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: studio.closeHelp) { Label(studio.pendingChallenge != nil ? "Skip" : "Back", systemImage: studio.pendingChallenge != nil ? "forward.end.fill" : "chevron.left").frame(minHeight: 44) }
                Spacer()
                if help { Button("Replay") { studio.selectLesson(0) }.frame(minHeight: 44) }
                else { Button("Privacy") { privacy = true }.frame(minHeight: 44) }
            }.font(poster.display(17)).buttonStyle(.plain)
            .sheet(isPresented: $privacy) { PrivacyPage(poster: poster) }
            PageTitle(poster: poster, title: help ? "How to play" : "Info")
            PageTabs(poster: poster, labels: labels, selected: studio.lesson, select: studio.selectLesson)
                .disabled(help)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if help {
                        ZStack {
                            example().allowsHitTesting(false).accessibilityHidden(true)
                            if studio.lesson < 3 {
                                PracticeHand(step: studio.lesson).id(studio.lesson)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                                PlayfieldGestures(piece: { studio.lesson }, input: studio.practice)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityIdentifier("practice-board")
                                    .accessibilityLabel(guide.lessons[studio.lesson].title)
                                    .accessibilityAction {
                                        studio.practice([.right, .flip, .drop][studio.lesson])
                                    }
                            }
                        }.frame(height: 248)
                        entry(guide.lessons[studio.lesson])
                        if studio.lesson == 3 {
                            Button(studio.pendingChallenge == nil ? "Got it" : "Play", action: studio.closeHelp)
                                .font(poster.display(21)).buttonStyle(.plain).frame(minHeight: 54)
                        }
                    } else if studio.lesson == 0 {
                        if studio.play != nil { row("Score  \(studio.status.score.formatted())", "Level  \(studio.status.level)") }
                        ForEach(3...10, id: \.self) { n in
                            row("\(n) letters", "\(Round.points[n].formatted()) pts")
                        }
                    } else {
                        ForEach(studio.lesson == 1 ? guide.bonuses : guide.levels, id: \.title) { entry($0) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.id(help ? 0 : studio.lesson)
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

private struct PracticeHand: View {
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduced)) { tick in
            let age = tick.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 1.8)
            let t = min(1, max(0, (age - 0.38) / 0.64))
            let p = t * t * (3 - 2 * t)
            let press = step == 1 ? sin(.pi * p) : 0
            let offset = reduced ? 0.5 : p
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 41)).foregroundStyle(.white)
                .background(Image(systemName: "hand.point.up.left").font(.system(size: 44)).foregroundStyle(.black))
                .shadow(color: .black.opacity(0.45), radius: 2, y: 2)
                .scaleEffect(1 - 0.22 * press)
                .opacity(reduced ? 1 : min(1, max(0, min(age - 0.16, 1.55 - age) * 6)))
                .offset(x: 18 + 71 * (step == 0 ? offset : 1), y: -4 + (step == 2 ? 96 * offset : 0))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct PrivacyPage: View {
    @Environment(\.dismiss) private var dismiss
    let poster: Poster
    private static let policy = Bundle.main.url(forResource: "dropcase-privacy", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MenuArt(name: "info").frame(width: 44, height: 44)
                .accessibilityHidden(true)
            PageTitle(poster: poster, title: "Privacy policy")
                .accessibilityIdentifier("privacy-title")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(verbatim: Self.policy?.components(separatedBy: "\n").dropFirst()
                        .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? "For privacy and deletion help, email hello@steale.co.")
                        .lineSpacing(4).textSelection(.enabled)
                    Link("Email Steale LLC", destination: URL(string: "mailto:hello@steale.co")!)
                        .foregroundStyle(poster.pageAccent)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Button("Done") { dismiss() }
                .buttonStyle(SecondaryKey(poster: poster))
        }.foregroundStyle(poster.ink)
            .frame(maxWidth: 540)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .presentationBackground(poster.paper)
    }
}
