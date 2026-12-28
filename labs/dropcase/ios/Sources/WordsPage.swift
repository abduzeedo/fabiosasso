import SwiftUI

extension Poster {
    func display(_ size: CGFloat) -> Font {
        switch self {
        case .gloss: return .custom("Fredoka-SemiBold", size: size)
        case .relief: return .custom("BarlowSemiCondensed-Bold", size: size)
        case .punch: return .custom("Anton-Regular", size: size * 0.93)
        }
    }
}

struct WordsPage: View {
    enum Section: String, CaseIterable { case round = "This round", collection = "Collection", dictionary = "Dictionary" }
    let poster: Poster
    let found: [String]
    let collected: Set<String>
    let dictionary: Set<String>
    let hiddenWords: Set<String>
    let glossary: Glossary
    let back: () -> Void
    @State private var section = Section.round
    @State private var query = ""
    @State private var sources = false
    @State private var matches: [String] = []
    @State private var limit = 30
    @State private var searching = false
    @FocusState private var editing: Bool

    private struct SearchRequest: Equatable {
        let section: Section
        let prefix: String
        let limit: Int
        let hiddenWords: Set<String>
    }

    private var prefix: String { query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
    private var accent: Color { poster.pageAccent }
    private func visible(_ word: String) -> Bool {
        dictionary.contains(word) && !hiddenWords.contains(word)
    }

    private var words: [String] {
        switch section {
        case .round:
            var seen = Set<String>()
            return found.reversed().filter { visible($0) && seen.insert($0).inserted }
        case .collection: return collected.filter { visible($0) && (prefix.isEmpty || $0.contains(prefix)) }.sorted()
        case .dictionary: return prefix.isEmpty ? ["JELLY","BOUNCE","TYPE"].filter(visible) : Array(matches.lazy.filter(visible).prefix(limit))
        }
    }

    @ViewBuilder private func source(_ name: String, _ subtitle: String, _ file: String) -> some View {
        Divider()
        DisclosureGroup {
            if let url = Bundle.main.url(forResource: file, withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                Text(verbatim: text).font(.subheadline).lineSpacing(4).textSelection(.enabled)
                    .padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(poster.display(24)).foregroundStyle(poster.pageAccent)
                Text(subtitle).font(.subheadline)
            }
        }.padding(.vertical, 16)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    if sources { sources = false } else { back() }
                } label: { Label("Back", systemImage: "chevron.left").frame(minHeight: 44) }
                Spacer()
                if !sources {
                    Button("Sources") { editing = false; sources = true }.frame(minHeight: 44)
                }
            }.font(poster.display(17)).buttonStyle(.plain)
            PageTitle(poster: poster, title: sources ? "Sources" : "Words")
            if sources {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Definitions come from WordNet 3.1. You can still play words that have no definition.")
                            .lineSpacing(4).padding(.bottom, 24)
                        source("Privacy", "Steale LLC · Rankings and deletion", "dropcase-privacy")
                        source("WordNet 3.1", "Princeton University", "wordnet-LICENSE")
                        source("Word list", "Sindre Sorhus · MIT license", "words-LICENSE")
                        source("Fredoka", "Gloss · SIL Open Font License", "fredoka-LICENSE")
                        source("Barlow Semi Condensed", "Relief · SIL Open Font License", "barlow-semi-condensed-LICENSE")
                        source("Anton", "Punch · SIL Open Font License", "anton-LICENSE")
                    }.tint(poster.pageAccent)
                }
            } else {
                PageTabs(poster: poster, labels: Section.allCases.map(\.rawValue),
                         selected: Section.allCases.firstIndex(of: section) ?? 0) { index in
                    editing = false
                    query = ""
                    section = Section.allCases[index]
                }
                if section != .round {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        TextField(section == .collection ? "Search saved words" : "Search the dictionary", text: $query)
                            .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.never)
                            .submitLabel(.search).onSubmit { editing = false }
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Clear search")
                        }
                    }.padding(.horizontal, 14).frame(height: 48)
                        .background(poster.ink.opacity(0.065), in: RoundedRectangle(cornerRadius: min(12,poster.radius)))
                        .padding(.top, 16).tint(accent)
                }
                results
            }
        }
        .onChange(of: query) { _,_ in limit = 30; matches = []; searching = !prefix.isEmpty }
        .task(id: SearchRequest(section: section, prefix: prefix, limit: limit, hiddenWords: hiddenWords)) {
            guard section == .dictionary, !prefix.isEmpty else { searching = false; return }
            let result = await glossary.search(prefix, in: dictionary, excluding: hiddenWords, limit: limit + 1)
            guard !Task.isCancelled else { return }
            matches = result
            searching = false
        }
        .padding(.horizontal, 24).frame(maxWidth: 540, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity).background(poster.paper.ignoresSafeArea())
    }

    private var results: some View {
        let items = words
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    let empty = section == .round ? "No words yet" : "No saved words yet"
                    Text(searching ? "Searching…" : prefix.isEmpty ? empty : "No matches")
                        .font(poster.display(26)).padding(.top, 34)
                    if prefix.isEmpty {
                        Text("Words you clear will appear here.").font(.body).padding(.top, 4)
                        Button("Explore dictionary") { section = .dictionary }
                            .font(poster.display(18)).foregroundStyle(accent).padding(.vertical, 16)
                    }
                } else {
                    if section == .dictionary && prefix.isEmpty {
                        Text("\(dictionary.count.formatted()) playable words").font(.subheadline).padding(.top, 18)
                    }
                    ForEach(items, id: \.self) { word in
                        WordRow(word: word, glossary: glossary, poster: poster, accent: accent)
                    }
                    if section == .dictionary && matches.count > limit {
                        Button("Show more") { limit += 30 }.font(poster.display(18)).padding(.vertical, 14)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.scrollDismissesKeyboard(.interactively).id(section.rawValue + prefix)
    }
}

private struct WordRow: View {
    let word: String
    let glossary: Glossary
    let poster: Poster
    let accent: Color
    @State private var entry: [String]?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(word).font(poster.display(28)).foregroundStyle(accent)
                Spacer()
                Text(entry?.first ?? "").font(.caption.monospaced())
            }
            Text(entry?.last ?? "…").font(.body).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 17).overlay(alignment: .bottom) { Divider() }
        .task(id: word) {
            guard entry == nil, !Task.isCancelled else { return }
            entry = await glossary.entry(word) ?? ["","No definition in WordNet."]
        }
    }
}
