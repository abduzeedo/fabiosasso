import Foundation
import GameKit

enum CloudStatus {
    case waiting, syncing, synced, paused, differentProfile
}

struct CloudProgress: Codable, Equatable {
    var version = 1
    var best: Int
    var words: Set<String>
    var tutorialComplete: Bool

    func merged(with other: Self) -> Self {
        Self(best: max(best, other.best), words: words.union(other.words),
             tutorialComplete: tutorialComplete || other.tutorialComplete)
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 6_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        let save = try JSONDecoder().decode(Self.self, from: data)
        guard save.version == 1, (0...Int(Int32.max)).contains(save.best),
              save.words.count <= 250_000,
              save.words.allSatisfy({ word in
                  (1...32).contains(word.utf8.count) && word.utf8.allSatisfy { (65...90).contains($0) }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return save
    }
    static func fetch(from player: GKLocalPlayer, named name: String) async throws
        -> ([GKSavedGame], Self?) {
        let saves = try await player.fetchSavedGames().filter { $0.name == name }
        var remote: Self?
        for save in saves {
            let progress = try decode(try await save.loadData())
            remote = remote.map { $0.merged(with: progress) } ?? progress
        }
        return (saves, remote)
    }

    func store(on player: GKLocalPlayer, named name: String, replacing saves: [GKSavedGame]) async throws {
        let data = try JSONEncoder().encode(self)
        guard data.count <= 6_000_000 else { throw CocoaError(.fileWriteOutOfSpace) }
        if saves.count > 1 {
            _ = try await player.resolveConflictingSavedGames(saves, with: data)
        } else {
            _ = try await player.saveGameData(data, withName: name)
        }
    }

}

extension GameCenterSession {
    func scheduleCloudSave(for studio: Studio) {
        cloudDelay?.cancel()
        guard linked, let playerID else { return }
        cloudDelay = Task { [weak self, weak studio] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, let studio else { return }
            await self.syncProgress(for: studio, playerID: playerID)
        }
    }

    private func syncProgress(for studio: Studio, playerID: String) async {
        guard isCurrentCloudPlayer(playerID) else { return }
        if cloudBusy { cloudPending = true; return }
        cloudBusy = true
        defer {
            cloudBusy = false
            if cloudPending { cloudPending = false; scheduleCloudSave(for: studio) }
        }
        let defaults = UserDefaults.standard
        if let owner = defaults.string(forKey: "cloudProgressOwner"), owner != playerID {
            cloudStatus = .differentProfile
            return
        }
        cloudStatus = .syncing
        let player = GKLocalPlayer.local
        let name = "dropcase-progress-v1-" + playerID
        do {
            let (saves, remote) = try await CloudProgress.fetch(from: player, named: name)
            guard isCurrentCloudPlayer(playerID) else { return }
            defaults.set(playerID, forKey: "cloudProgressOwner")
            let local = studio.cloudProgress
            let merged = remote.map { local.merged(with: $0) } ?? local
            studio.restoreProgress(merged)
            if saves.count > 1 || remote != merged {
                try await merged.store(on: player, named: name, replacing: saves)
            }
            if isCurrentCloudPlayer(playerID) { cloudStatus = .synced }
        } catch {
            if isCurrentCloudPlayer(playerID) { cloudStatus = .paused }
        }
    }

    private func isCurrentCloudPlayer(_ playerID: String) -> Bool {
        linked && self.playerID == playerID && GKLocalPlayer.local.isAuthenticated &&
            GKLocalPlayer.local.teamPlayerID == playerID
    }
}
