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

@MainActor
final class GameCenterSession: ObservableObject {
    @Published private(set) var linked = false
    @Published private(set) var playerID: String?
    @Published var cloudStatus: CloudStatus = .waiting
    var cloudDelay: Task<Void, Never>?
    var cloudBusy = false
    var cloudPending = false
    @Published private(set) var signingIn = false
    @Published private(set) var signInIssue = false
    private var started = false
    private let defaults = UserDefaults.standard

    func start(manual: Bool = false) {
        if manual {
            defaults.set(true, forKey: "useGameCenter")
        } else if started || defaults.object(forKey: "useGameCenter") as? Bool == false {
            return
        }
        started = true
        signingIn = true
        signInIssue = false
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, error in
            Task { @MainActor in
                guard let self, self.defaults.object(forKey: "useGameCenter") as? Bool != false else { return }
                if let controller {
                    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                        .first { $0.activationState == .foregroundActive }
                    if var presenter = scene?.keyWindow?.rootViewController {
                        while let next = presenter.presentedViewController { presenter = next }
                        if presenter !== controller { presenter.present(controller, animated: true) }
                        return
                    }
                    self.started = false
                }
                self.linked = GKLocalPlayer.local.isAuthenticated
                self.playerID = self.linked ? GKLocalPlayer.local.teamPlayerID : nil
                self.signingIn = false
                self.signInIssue = !self.linked && (manual || error != nil)
                if let error { NSLog("Game Center: %@", error.localizedDescription) }
            }
        }
    }

    func useGuest() {
        defaults.set(false, forKey: "useGameCenter")
        GKLocalPlayer.local.authenticateHandler = nil
        linked = false
        playerID = nil
        cloudDelay?.cancel()
        cloudStatus = .waiting
        signingIn = false
        signInIssue = false
    }
}

struct RankingsPage: View {
    @ObservedObject var gameCenter: GameCenterSession
    private var linked: Bool { gameCenter.linked }
    struct Entry: Decodable {
        let rank, score: Int
        let mine: Bool
        let tag: String
    }
    let poster: Poster
    let round: Round?
    let back: () -> Void
    let retrySync: () -> Void
    @State private var privacy = false
    @State private var confirmDeletion = false
    @AppStorage("rankGuest") private var guest = ""
    @AppStorage("postedRound") private var posted = ""
    @State private var tab = 0
    @State private var loading = false
    @State private var rows: [Entry] = []
    @State private var message = ""
    @State private var canRetry = false

    private var syncDetail: String {
        guard linked else {
            if gameCenter.signingIn { return "Connecting to Game Center…" }
            if gameCenter.signInIssue { return "Sign-in didn’t finish. Try Connect or sign in to Game Center in Settings." }
            return "Connect to Game Center to keep your progress when you switch devices."
        }
        switch gameCenter.cloudStatus {
        case .waiting, .syncing: return "Syncing your progress…"
        case .synced: return "Your progress is backed up."
        case .paused: return "Your progress is safe on this device. You can keep playing."
        case .differentProfile: return "Switch to the original Game Center profile to sync this progress."
        }
    }

    private var account: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: linked ? "checkmark.circle.fill" : "person.crop.circle")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(poster.pageAccent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(linked ? "Connected to Game Center" : "Playing as a guest")
                    .font(poster.display(17))
                    .accessibilityAddTraits(.isHeader)
                if linked && gameCenter.cloudStatus == .paused {
                    Text("Cloud sync paused").font(poster.display(15))
                } else if linked && gameCenter.cloudStatus == .differentProfile {
                    Text("Cloud save belongs to another profile").font(poster.display(15))
                }
                Text(syncDetail).font(.footnote)
                    .foregroundStyle(poster.ink.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                if linked && gameCenter.cloudStatus == .paused {
                    Button("Try again", action: retrySync).font(poster.display(16))
                        .foregroundStyle(poster.pageAccent)
                        .frame(minHeight: 44, alignment: .leading)
                        .accessibilityLabel("Try cloud sync again")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(poster.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(poster.ink.opacity(0.19)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: back) { Label("Back", systemImage: "chevron.left") }
                Spacer()
                Button(linked ? "Use guest" : "Connect") {
                    if linked { gameCenter.useGuest() }
                    else { gameCenter.start(manual: true) }
                }.disabled(loading)
            }.font(poster.display(17)).frame(minHeight: 44)
            PageTitle(poster: poster, title: "Rankings")
            PageTabs(poster: poster, labels: ["All time", "Today", "Daily"], selected: tab) { i in
                tab = i
                Task { await load() }
            }.disabled(loading)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    account
                    let hint = RankingsConfig.shared?.clue(round?.day ?? RankingsConfig.day) ?? ""
                    if tab == 2 {
                        Text("Mystery word · " + hint)
                            .font(poster.display(19)).foregroundStyle(poster.pageAccent)
                    }
                    if let round, round.score > 0, posted != round.roundID {
                        Text("Your score · \(round.score.formatted())").font(poster.display(23))
                        Text("Your score will be public under an automatically generated name.").font(.subheadline)
                        Button("Post score") { Task { await load(post: true) } }
                            .font(poster.display(20)).foregroundStyle(poster.pageAccent)
                            .frame(minHeight: 44).disabled(loading)
                    }
                    if message == "No scores yet." {
                        VStack(spacing: 12) {
                            MenuArt(name: "cup").frame(width: 126, height: 126)
                                .rotationEffect(.degrees(-8)).shadow(color: .orange.opacity(0.2), radius: 6, y: 6)
                            Text("Claim first place").font(poster.display(28))
                            Text("Post a score at the end of a round.").font(.subheadline)
                        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 32)
                    } else { Text(message).font(.subheadline) }
                    if canRetry {
                        Button("Try again") { Task { await load() } }
                            .font(poster.display(16)).foregroundStyle(poster.pageAccent)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Try loading rankings again")
                    }
                    ForEach(rows, id: \.rank) { row in
                        HStack {
                            Text("#\(row.rank)").frame(minWidth: 40, alignment: .leading)
                            Text(row.tag + (row.mine ? " · You" : ""))
                            Spacer()
                            Text(row.score.formatted())
                        }.font(poster.display(20)).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(row.mine ? poster.pageAccent : poster.ink)
                        Divider()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 18)
            }
            Divider()
            HStack {
                Button("Privacy") { privacy = true }
                    .font(poster.display(17)).frame(minHeight: 44)
                    .sheet(isPresented: $privacy) { PrivacyPage(poster: poster) }
                Spacer()
                Button("Delete scores") { confirmDeletion = true }
                    .font(poster.display(17)).frame(minHeight: 44).disabled(loading)
            }
        }.buttonStyle(.plain).padding(.horizontal,24).frame(maxWidth:540)
            .frame(maxWidth:.infinity).background(poster.paper.ignoresSafeArea())
            .sheet(isPresented: $confirmDeletion) { deletePrompt }
            .onAppear {
                UserDefaults.standard.removeObject(forKey: "publicTag")
                tab = round?.challenge == true ? 2 : 0
            }
            .onChange(of: linked) { _, _ in confirmDeletion = false }
            .onChange(of: gameCenter.playerID) { _, _ in confirmDeletion = false }
            .task(id: linked) { await load() }
    }

    private var deletePrompt: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(poster: poster, title: "Delete all scores?")
                Text("This permanently removes the public ranking scores for \(linked ? "your Game Center profile" : "this device’s guest profile"), including Daily Challenge results. Your personal best and word collection stay on this device.")
                    .lineSpacing(4)
                HStack(spacing: 12) {
                    Button("Keep scores", role: .cancel) { confirmDeletion = false }
                        .buttonStyle(SecondaryKey(poster: poster))
                    Button(role: .destructive) {
                        confirmDeletion = false
                        Task { await load(delete: true) }
                    } label: {
                        Text("Delete scores").font(poster.display(16))
                            .foregroundStyle(poster.ink)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(poster.key, in: RoundedRectangle(cornerRadius: min(poster.radius, 18)))
                    }.buttonStyle(.plain)
                }
            }.frame(maxWidth: 440).padding(24).frame(maxWidth: .infinity, alignment: .top)
        }.foregroundStyle(poster.ink)
            .presentationDetents([.medium, .large])
            .presentationBackground(poster.paper)
            .presentationDragIndicator(.visible)
    }

    @MainActor private func load(post: Bool = false, delete: Bool = false) async {
        guard !loading, let config = RankingsConfig.shared else { return }
        loading = true
        let wasLinked = linked
        defer {
            loading = false
            if linked != wasLinked { Task { await load() } }
        }
        rows = []
        canRetry = false
        message = delete ? "Deleting scores…" : post ? "Posting your score…" : "Loading rankings…"
        if guest.isEmpty { guest = UUID().uuidString }
        if post, let round, (tab == 2) != round.challenge { tab = round.challenge ? 2 : 0 }
        var body: [String:Any] = ["today": tab != 0, "challenge": tab == 2]
        if !linked { body["guest"] = guest }
        if delete { body["deleteScores"] = true }
        if post, let round {
            body["tag"] = "PLAYER"
            body["round"] = round.roundID
            body["moves"] = round.moves
            body["wordSet"] = 2
            body["score"] = round.score
            body["day"] = round.day
        }
        do {
            if linked {
                let player = GKLocalPlayer.local
                guard player.isAuthenticated else {
                    message = "Game Center needs to reconnect. Connect again or continue as a guest."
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
            guard wasLinked == linked else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
            let result = try JSONDecoder().decode([Entry].self, from:data)
            if delete {
                guard http.value(forHTTPHeaderField: "X-Dropcase-Deleted") == "1", result.isEmpty else {
                    throw URLError(.badServerResponse)
                }
                loading = false
                await load()
                if message == "Best score per player" || message == "No scores yet." { message = "Scores deleted." }
                return
            }
            rows = result
            if post, let round { posted = round.roundID }
            message = (post ? "Posted · " : "") + (rows.isEmpty ? "No scores yet." : "Best score per player")
        } catch {
            message = delete ? "We couldn’t confirm that your scores were deleted. Try again or email hello@steale.co."
                : post ? "Your score is still here. Tap Post score to try again." : "We couldn’t load the rankings."
            canRetry = !post && !delete
        }
    }
}
