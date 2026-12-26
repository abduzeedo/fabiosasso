import SwiftUI
import GameKit

struct RankingsConfig: Decodable {
    let url: URL
    let key: String
    let words: [String]
    let clues: [String:String]
    let openings: [[String]]
    let deck: [String]
    func clue(_ day: Int) -> String {
        let word = target(day)
        return (clues[word] ?? "") + " · " + String(word.count) + " letters"
    }
    func hand(day: Int, turn: Int) -> [Character] {
        let start = openings[day % words.count]
        return Array(turn < start.count ? start[turn] : deck[(day * 37 + turn - start.count) % deck.count])
    }
    static var day: Int { Int(Date().timeIntervalSince1970 / 86400) }
    static let shared: RankingsConfig? = {
        guard let file = Bundle.main.url(forResource: "ranking", withExtension: "json"),
              let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }()
    func target(_ day: Int) -> String { words[day % words.count] }
}

struct RankingsPage: View {
    struct Entry: Decodable {
        let rank, score: Int
        let mine: Bool
        let tag: String
    }
    let poster: Poster
    let round: Round?
    let back: () -> Void
    @AppStorage("publicTag") private var tag = ""
    @AppStorage("rankGuest") private var guest = ""
    @AppStorage("postedRound") private var posted = ""
    @AppStorage("useGameCenter") private var linked = false
    @State private var tab = 0
    @State private var loading = false
    @State private var rows: [Entry] = []
    @State private var message = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: back) { Label("Back", systemImage: "chevron.left") }
                Spacer()
                Button(linked ? "Use guest" : "Game Center") {
                    if linked {
                        GKLocalPlayer.local.authenticateHandler = nil
                        linked = false
                        Task { await load() }
                    } else { connect() }
                }.disabled(loading)
            }.font(poster.display(17)).frame(minHeight: 44)
            PageTitle(poster: poster, title: "Rankings")
            PageTabs(poster: poster, labels: ["All time", "Today", "Daily"], selected: tab) { i in
                tab = i
                Task { await load() }
            }.disabled(loading)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let hint = RankingsConfig.shared?.clue(round?.day ?? RankingsConfig.day) ?? ""
                    if tab == 2 {
                        Text("Mystery word · " + hint)
                            .font(poster.display(19)).foregroundStyle(poster.pageAccent)
                    }
                    if let round, round.score > 0, posted != round.roundID {
                        Text("Your score · \(round.score.formatted())").font(poster.display(23))
                        HStack {
                            TextField("Tag or initials", text: $tag)
                                .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.characters)
                                .onChange(of: tag) { _, value in
                                    tag = String(value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(12))
                                }.padding(12).background(poster.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            Button("Post score") { editing = false; Task { await load(post: true) } }
                                .disabled(tag.isEmpty || loading)
                        }.font(poster.display(19))
                        Text("Your tag and score will be public.").font(.footnote)
                    }
                    if message == "No scores yet." {
                        VStack(spacing: 12) {
                            MenuArt(name: "cup").frame(width: 126, height: 126)
                                .rotationEffect(.degrees(-8)).shadow(color: .orange.opacity(0.2), radius: 6, y: 6)
                            Text("Claim first place").font(poster.display(28))
                            Text("Post a score at the end of a round.").font(.subheadline)
                        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 32)
                    } else { Text(message).font(.subheadline) }
                    ForEach(rows, id: \.rank) { row in
                        HStack {
                            Text("#\(row.rank)").frame(minWidth: 40, alignment: .leading)
                            Text(row.tag + (row.mine ? " · You" : ""))
                            Spacer()
                            Text(row.score.formatted())
                        }.font(poster.display(20)).foregroundStyle(row.mine ? poster.pageAccent : poster.ink)
                        Divider()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 18)
            }
        }.buttonStyle(.plain).padding(.horizontal,24).frame(maxWidth:540)
            .frame(maxWidth:.infinity).background(poster.paper.ignoresSafeArea())
            .task { tab = round?.challenge == true ? 2 : 0; await load() }
    }

    private func connect() {
        let player = GKLocalPlayer.local
        player.authenticateHandler = { controller, _ in
            if let controller {
                let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow
                window?.rootViewController?.present(controller, animated: true)
            } else if player.isAuthenticated {
                linked = true
                Task { await load() }
            } else { message = "Game Center unavailable. You can play as a guest." }
        }
    }

    @MainActor private func load(post: Bool = false) async {
        guard !loading, let config = RankingsConfig.shared else { return }
        loading = true
        defer { loading = false }
        rows = []
        message = post ? "Posting…" : "Loading…"
        if guest.isEmpty { guest = UUID().uuidString }
        if post, let round, (tab == 2) != round.challenge { tab = round.challenge ? 2 : 0 }
        var body: [String:Any] = ["guest": guest, "today": tab != 0, "challenge": tab == 2]
        if post, let round {
            body["tag"] = tag
            body["round"] = round.roundID
            body["moves"] = round.moves
            body["score"] = round.score
            body["day"] = round.day
        }
        do {
            if linked {
                let player = GKLocalPlayer.local
                guard player.isAuthenticated else {
                    linked = false
                    message = "Tap Game Center to reconnect or select a tab for guest rankings."
                    return
                }
                let (url, signature, salt, time): (URL, Data, Data, UInt64) = try await withCheckedThrowingContinuation { continuation in
                    player.fetchItems(forIdentityVerificationSignature: { url, signature, salt, time, error in
                        guard let url, let signature, let salt else {
                            continuation.resume(throwing: error ?? URLError(.userAuthenticationRequired))
                            return
                        }
                        continuation.resume(returning: (url, signature, salt, time))
                    })
                }
                body["auth"] = ["provider":"apple","id":player.teamPlayerID,"url":url.absoluteString,
                                "signature":signature.base64EncodedString(),"salt":salt.base64EncodedString(),"time":String(time)]
            }
            var request = URLRequest(url:config.url, timeoutInterval:15)
            request.httpMethod = "POST"
            request.setValue(config.key, forHTTPHeaderField:"apikey")
            request.setValue("application/json", forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject:body)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            rows = try JSONDecoder().decode([Entry].self, from:data)
            if post, let round { posted = round.roundID }
            message = (post ? "Posted · " : "") + (rows.isEmpty ? "No scores yet." : "Best score per player")
        } catch { message = post ? "Couldn’t post. Try again." : "Rankings unavailable. Tap a tab to retry." }
    }
}
