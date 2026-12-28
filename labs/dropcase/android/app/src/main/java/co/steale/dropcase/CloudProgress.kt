package co.steale.dropcase

import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.games.PlayGames
import com.google.android.gms.games.SnapshotsClient
import com.google.android.gms.games.snapshot.SnapshotMetadataChange
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit

private data class Progress(val best: Int, val words: Set<String>, val tutorialComplete: Boolean) {
    fun merge(other: Progress) = Progress(
        maxOf(best, other.best), words + other.words, tutorialComplete || other.tutorialComplete
    )

    fun bytes(): ByteArray = JSONObject()
        .put("version", 1).put("best", best).put("words", JSONArray(words.sorted()))
        .put("tutorialComplete", tutorialComplete).toString().toByteArray()

    companion object {
        val empty = Progress(0, emptySet(), false)
        fun parse(bytes: ByteArray): Progress {
            if (bytes.isEmpty()) return empty
            require(bytes.size <= 6_000_000)
            val json = JSONObject(bytes.decodeToString(throwOnInvalidSequence = true))
            require(json.get("version") == 1)
            val best = json.get("best") as? Int ?: error("Invalid personal best")
            require(best >= 0)
            val entries = json.getJSONArray("words")
            require(entries.length() <= 250_000)
            val words = buildSet {
                for (i in 0 until entries.length()) {
                    val word = entries.get(i) as? String ?: error("Invalid word")
                    require(word.length in 1..32 && word.all { it in 'A'..'Z' })
                    add(word)
                }
            }
            return Progress(best, words, json.getBoolean("tutorialComplete"))
        }

        fun local(prefs: SharedPreferences) = Progress(prefs.getInt("best", 0),
            prefs.getStringSet("collection", emptySet()).orEmpty().toSet(),
            prefs.getBoolean("didPractice", false))
    }
}

internal enum class CloudStatus { WAITING, SYNCING, SYNCED, PAUSED, DIFFERENT_PROFILE }

internal class CloudProgress(private val host: MainActivity, private val prefs: SharedPreferences) {
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val attempt = Runnable(::start)
    private var busy = false
    private var queued = false
    @Volatile private var closed = false
    var status = CloudStatus.WAITING
        private set

    fun schedule(immediate: Boolean = false) {
        if (!eligible()) return
        handler.removeCallbacks(attempt)
        handler.postDelayed(attempt, if (immediate) 0 else 1800)
    }

    fun stop() {
        closed = true
        handler.removeCallbacks(attempt)
        executor.shutdownNow()
    }

    private fun eligible() = !closed && host.playAuthenticated && prefs.getBoolean("playGames", true)

    private fun start() {
        if (!eligible()) return
        if (busy) { queued = true; return }
        busy = true
        status = CloudStatus.SYNCING
        host.cloudProgressChanged()
        executor.execute {
            val result = runCatching { sync() }.getOrElse { error ->
                if (!closed) {
                    val cause = if (error is ExecutionException) error.cause ?: error else error
                    val code = (cause as? ApiException)?.statusCode
                    Log.w("DropcaseCloud", "Progress sync paused: ${code ?: cause.javaClass.simpleName}")
                }
                SyncResult(CloudStatus.PAUSED)
            }
            handler.post {
                busy = false
                if (eligible()) {
                    status = result.status
                    result.progress?.let {
                        val merged = Progress.local(prefs).merge(it)
                        prefs.edit().putInt("best", merged.best).putBoolean("didPractice", merged.tutorialComplete)
                            .putStringSet("collection", merged.words).apply()
                    }
                    host.cloudProgressChanged()
                }
                if (queued) { queued = false; schedule() }
            }
        }
    }

    private data class SyncResult(val status: CloudStatus, val progress: Progress? = null)

    private fun sync(): SyncResult {
        val players = PlayGames.getPlayersClient(host)
        val player = await(players.currentPlayerId)
        require(player.isNotBlank())
        val owner = prefs.getString("cloudProgressOwner", null)
        if (owner != null && owner != player)
            return SyncResult(CloudStatus.DIFFERENT_PROFILE)
        val snapshots = PlayGames.getSnapshotsClient(host)
        fun verifyPlayer() {
            check(eligible() && await(players.currentPlayerId) == player)
        }
        var result = await(snapshots.open("dropcase-progress-v1", true, SnapshotsClient.RESOLUTION_POLICY_MANUAL))
        repeat(5) { attempt ->
            if (result.isConflict) {
                val conflict = requireNotNull(result.conflict)
                val left = conflict.snapshot
                val right = conflict.conflictingSnapshot
                val merged = try {
                    check(attempt < 4) { "Unresolved saved game conflict" }
                    verifyPlayer()
                    Progress.local(prefs).merge(Progress.parse(left.snapshotContents.readFully()))
                        .merge(Progress.parse(right.snapshotContents.readFully()))
                } catch (error: Exception) {
                    snapshots.discardAndClose(left)
                    snapshots.discardAndClose(right)
                    throw error
                }
                val output = conflict.resolutionSnapshotContents
                check(output.writeBytes(merged.bytes()))
                verifyPlayer()
                prefs.edit().putString("cloudProgressOwner", player).apply()
                val change = SnapshotMetadataChange.Builder().setDescription("Dropcase progress").build()
                result = await(snapshots.resolveConflict(conflict.conflictId, left.metadata.snapshotId, change, output))
            } else {
                val snapshot = requireNotNull(result.data)
                var closedSnapshot = false
                try {
                    verifyPlayer()
                    val remote = Progress.parse(snapshot.snapshotContents.readFully())
                    val merged = Progress.local(prefs).merge(remote)
                    if (merged != remote) {
                        check(snapshot.snapshotContents.writeBytes(merged.bytes()))
                        verifyPlayer()
                        prefs.edit().putString("cloudProgressOwner", player).apply()
                        closedSnapshot = true
                        await(snapshots.commitAndClose(snapshot,
                            SnapshotMetadataChange.Builder().setDescription("Dropcase progress").build()))
                    } else {
                        prefs.edit().putString("cloudProgressOwner", player).apply()
                    }
                    verifyPlayer()
                    return SyncResult(CloudStatus.SYNCED, merged)
                } finally {
                    if (!closedSnapshot) snapshots.discardAndClose(snapshot)
                }
            }
        }
        error("Unresolved saved game conflict")
    }

    private fun <T> await(task: Task<T>): T = Tasks.await(task, 15, TimeUnit.SECONDS)
}
