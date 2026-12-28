package co.steale.dropcase

import android.app.Activity
import android.app.Dialog
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.widget.*
import com.google.android.gms.games.PlayGames
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

internal fun android.content.Context.gamesConfigured() =
    (getString(R.string.games_project_id).toLongOrNull() ?: 0L) > 0

private fun Activity.serverConfigured() =
    getString(R.string.games_web_client).endsWith(".apps.googleusercontent.com")

class RankingsPage(private val host: MainActivity, poster: Poster, private val config: JSONObject,
                   private val round: Round?, target: String, val back: () -> Unit) : ReadingPage(host,poster) {
    private val prefs = host.getSharedPreferences("dropcase",0)
    private val guest = prefs.getString("guest",null) ?: UUID.randomUUID().toString().also {
        prefs.edit().putString("guest",it).apply()
    }
    private val rows = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
    private val message = text("",15,Typeface.DEFAULT).apply {
        accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
    }
    private val retryRankings = action("Try again") { refresh() }.apply {
        setTextColor(accent)
        visibility = GONE
    }
    private val form = LinearLayout(host)
    private var authenticated = host.playAuthenticated
    private var linked = authenticated && host.serverConfigured() && prefs.getBoolean("playGames",true)
    private val identity = text("",17)
    private val profileMark = View(host)
    private val progressTitle = text("",15)
    private val progressDetail = text("",14,Typeface.DEFAULT)
    private val retrySync = action("Try again") { host.retryCloudProgress() }.apply { setTextColor(accent) }
    private val account = LinearLayout(host).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(14),dp(12),dp(14),dp(12))
        background = GradientDrawable().apply {
            cornerRadius = dp(16).toFloat()
            setColor((poster.ink and 0xffffff) or 0x0c000000)
            setStroke(dp(1),hairline)
        }
        addView(LinearLayout(host).apply {
            gravity = android.view.Gravity.CENTER_VERTICAL
            addView(profileMark,LinearLayout.LayoutParams(dp(9),dp(9)).apply { marginEnd = dp(9) })
            addView(identity,LinearLayout.LayoutParams(0,-2,1f))
        })
        addView(progressTitle,LinearLayout.LayoutParams(-1,-2).apply { topMargin = dp(4) })
        addView(progressDetail)
        addView(retrySync)
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    private var signInIssue = false
    private var tab = if (round?.challenge == true) 2 else 0
    private var busy = false
    private val usingPlayGames get() = authenticated && prefs.getBoolean("playGames", true)
    private val connect = action(if (usingPlayGames) "Use guest" else "Play Games") {
        if (!busy) {
            if (!host.gamesConfigured()) {
                updateStatus()
            } else if (usingPlayGames) setLinked(false)
            else {
                busy = true
                PlayGames.getGamesSignInClient(host).signIn().addOnCompleteListener {
                    busy = false
                    if (!isAttachedToWindow) return@addOnCompleteListener
                    if (it.isSuccessful && it.result.isAuthenticated) {
                        authenticated = true
                        setLinked(true)
                        host.playGamesConnected()
                    }
                    else {
                        signInIssue = true
                        updateStatus()
                    }
                }
            }
        }
    }
    private val hint = text("Mystery word · " + config.getJSONObject("clues").getString(target) + " · " + target.length + " letters",18)
    init {
        prefs.edit().remove("tag").apply()
        header("Rankings",listOf("All time","Today","Daily"),back,connect) {
            if (!busy) { tab = it; refresh() }
        }
        val content = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
        page.addView(ScrollView(host).apply { addView(content) },LinearLayout.LayoutParams(-1,0,1f))
        updateStatus()
        content.addView(account,LinearLayout.LayoutParams(-1,-2).apply {
            topMargin = dp(14)
            bottomMargin = dp(12)
        })
        content.addView(hint.apply {
            setTextColor(accent)
            minHeight = dp(56)
        })
        if (round != null && round.score > 0 && prefs.getString("posted","") != round.roundID) {
            content.addView(text("Your score · %,d".format(round.score),23))
            form.addView(action("Post score") { refresh(true) })
            content.addView(form)
            content.addView(text("Your generated alias, rank and score will be public.",14))
        }
        message.minHeight = dp(44)
        content.addView(message)
        content.addView(retryRankings)
        val privacy = action("Privacy") {
            val policy = host.assets.open("dropcase-privacy.txt").bufferedReader().use { it.readText() }
            showRankingDialog("Privacy policy", policy.substringAfter("\n").trimStart(), "Done", privacy = true)
        }
        val tools = LinearLayout(host)
        tools.addView(privacy,LinearLayout.LayoutParams(0,-2,1f))
        tools.addView(action("Delete scores") {
            if (!busy) {
                val confirmedLinked = linked
                val profile = if (linked) "your connected Play Games profile" else "this device’s guest profile"
                showRankingDialog("Delete all scores?",
                    "This permanently removes the public ranking scores for $profile, including Daily Challenge results. Your personal best and word collection stay on this device.",
                    "Keep scores") {
                    if (linked == confirmedLinked) refresh(delete = true)
                }
            }
        }.apply { setTextColor(accent) })
        page.addView(tools)
        content.addView(rows)
        page.requestFocus()
        post { refresh() }
    }

    private fun showRankingDialog(title: String, details: String, dismiss: String,
                                  privacy: Boolean = false, delete: (() -> Unit)? = null) {
        val dialog = Dialog(host)
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        val bounds = host.windowManager.currentWindowMetrics.bounds
        val radius = dp(if (poster == Poster.GLOSS) 24 else poster.radius.toInt()).toFloat()
        val card = LinearLayout(host).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20),dp(18),dp(20),dp(20))
            background = GradientDrawable().apply {
                cornerRadius = radius
                setColor(opaque(poster.paper))
                setStroke(dp(1),hairline)
            }
        }
        if (privacy) {
            card.addView(ImageView(host).apply {
                setImageBitmap(host.assets.open("menu-info.png").use { BitmapFactory.decodeStream(it) })
                importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
            }, LinearLayout.LayoutParams(dp(44), dp(44)).apply { bottomMargin = dp(6) })
        }
        card.addView(text(if (poster == Poster.PUNCH) title.uppercase() else title,32).apply {
            isAccessibilityHeading = true
            if (poster == Poster.PUNCH) {
                setTextColor(opaque(poster.key))
                setShadowLayer(0.01f,-dp(2).toFloat(),dp(2).toFloat(),ink)
            }
        })
        val body = ScrollView(host).apply {
            addView(text(details,16,Typeface.DEFAULT).apply {
                setLineSpacing(dp(4).toFloat(),1f)
                if (privacy) setTextIsSelectable(true)
            })
        }
        val fittedBody = object : FrameLayout(host) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                // Keep both actions reachable when the text needs to scroll.
                val maxHeight = (bounds.height() - dp(if (privacy) 240 else 230)).coerceIn(dp(64),dp(420))
                super.onMeasure(widthMeasureSpec, MeasureSpec.makeMeasureSpec(maxHeight,MeasureSpec.AT_MOST))
            }
        }.apply { addView(body, FrameLayout.LayoutParams(-1,-2)) }
        card.addView(fittedBody,LinearLayout.LayoutParams(-1,-2).apply { topMargin = dp(10) })
        val buttons = LinearLayout(host).apply { orientation = LinearLayout.HORIZONTAL }
        fun button(label: String, primary: Boolean, click: () -> Unit): TextView = action(label,click).apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
            setPadding(dp(8),dp(4),dp(8),dp(4))
            val face = if (primary) opaque(poster.key) else when (poster) {
                Poster.GLOSS -> opaque(0xfff6e4)
                Poster.RELIEF -> opaque(0xf5f8fa)
                Poster.PUNCH -> opaque(0xffdf73)
            }
            val highlight = if (poster == Poster.PUNCH) face else
                android.graphics.Color.rgb((Color.red(face) * 3 + 255) / 4,
                    (Color.green(face) * 3 + 255) / 4,(Color.blue(face) * 3 + 255) / 4)
            val surface = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,intArrayOf(highlight,face)).apply {
                cornerRadius = radius
                setStroke(dp(1),hairline)
            }
            background = android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(hairline),surface,null)
        }
        buttons.addView(button(dismiss,delete == null) { dialog.dismiss() },LinearLayout.LayoutParams(0,-1,1f))
        if (delete != null) {
            buttons.addView(button("Delete scores",true) { dialog.dismiss(); delete() },
                LinearLayout.LayoutParams(0,-1,1f).apply { marginStart = dp(10) })
        }
        card.addView(buttons,LinearLayout.LayoutParams(-1,-2).apply { topMargin = dp(18) })
        card.accessibilityPaneTitle = title
        dialog.setContentView(card)
        dialog.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setDimAmount(0.48f)
        }
        dialog.show()
        dialog.window?.setLayout(minOf(dp(440), bounds.width() - dp(32)),-2)
    }
    fun authenticationChanged(value: Boolean) {
        authenticated = value
        if (busy) return
        val useProfile = value && host.serverConfigured() && prefs.getBoolean("playGames",true)
        if (linked != useProfile) {
            linked = useProfile
            refresh()
        }
        updateStatus()
    }

    fun cloudStatusChanged() = updateStatus()

    private fun updateStatus() {
        val active = usingPlayGames
        connect.text = if (active) "Use guest" else "Connect"
        connect.visibility = if (host.gamesConfigured()) VISIBLE else GONE
        identity.text = if (active) "Connected to Play Games" else "Playing as a guest"
        profileMark.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            if (active) setColor(accent) else setStroke(dp(1),ink)
        }
        val status = host.cloudProgressStatus
        val title = when {
            !active -> ""
            status == CloudStatus.PAUSED -> "Cloud sync paused"
            status == CloudStatus.DIFFERENT_PROFILE -> "Cloud save belongs to another profile"
            else -> ""
        }
        progressTitle.text = title
        progressTitle.visibility = if (title.isEmpty()) GONE else VISIBLE
        progressDetail.text = when {
            !active && signInIssue -> "Sign-in didn’t finish. Try Connect again whenever you’re ready."
            !active && !host.gamesConfigured() -> "Your progress is saved on this device."
            !active -> "Connect to Play Games to keep your progress when you switch devices."
            status == CloudStatus.SYNCED -> "Your progress is backed up."
            status == CloudStatus.PAUSED -> "Your progress is safe on this device. You can keep playing."
            status == CloudStatus.DIFFERENT_PROFILE -> "Switch to the original Play Games profile to sync this progress."
            else -> "Syncing your progress…"
        }
        retrySync.visibility = if (active && status == CloudStatus.PAUSED) VISIBLE else GONE
    }

    private fun setLinked(value: Boolean) {
        signInIssue = false
        linked = value && host.serverConfigured()
        prefs.edit().putBoolean("playGames",value).apply()
        updateStatus()
        refresh()
    }
    private fun refresh(submit: Boolean = false, delete: Boolean = false) {
        if (busy) return
        if (submit && round != null && (tab == 2) != round.challenge) tab = if (round.challenge) 2 else 0
        val body = JSONObject().put("today",tab != 0).put("challenge",tab == 2)
        if (delete) body.put("deleteScores",true)
        else if (submit && round != null) {
            body.put("round",round.roundID).put("tag","PLAYER").put("score",round.score)
                .put("day",round.day).put("moves",round.moves.toString()).put("wordSet",2)
        }
        busy = true
        underline(tab)
        hint.visibility = if (tab == 2) VISIBLE else GONE
        rows.removeAllViews()
        retryRankings.visibility = GONE
        message.text = if (delete) "Deleting scores…" else if (submit) "Posting your score…" else "Loading rankings…"
        if (!linked) send(body.put("guest",guest))
        else PlayGames.getGamesSignInClient(host).requestServerSideAccess(host.getString(R.string.games_web_client),false)
            .addOnCompleteListener {
                if (!isAttachedToWindow) return@addOnCompleteListener
                if (it.isSuccessful) send(body.put("auth",JSONObject().put("provider","google").put("code",it.result)))
                else {
                    busy = false
                    message.text = if (delete) "Couldn’t verify your profile to delete scores."
                        else if (submit) "Couldn’t verify your profile to post this score."
                        else "Couldn’t verify your Play Games profile for rankings."
                    if (!submit && !delete) retryRankings.visibility = VISIBLE
                }
            }
    }
    private data class Ranking(val rank: Int,val tag: String,val score: Int,val mine: Boolean)

    private fun send(body: JSONObject) {
        val deleting = body.optBoolean("deleteScores")
        Thread {
            val result = runCatching {
                val http = URL(config.getString("url")).openConnection() as HttpURLConnection
                try {
                    http.connectTimeout = 10000
                    http.readTimeout = 15000
                    http.doOutput = true
                    http.requestMethod = "POST"
                    http.setRequestProperty("apikey",config.getString("key"))
                    http.setRequestProperty("Content-Type","application/json")
                    http.outputStream.use { it.write(body.toString().toByteArray()) }
                    val entries = JSONArray(http.inputStream.bufferedReader().use { it.readText() })
                    if (deleting) {
                        // Older servers may return a normal, empty leaderboard for an unknown command.
                        check(http.responseCode == 200 && http.getHeaderField("X-Dropcase-Deleted") == "1" && entries.length() == 0)
                    }
                    List(entries.length()) { index ->
                        val entry = entries.getJSONObject(index)
                        Ranking(entry.getInt("rank"),entry.getString("tag"),entry.getInt("score"),entry.getBoolean("mine"))
                    }
                } finally { http.disconnect() }
            }.getOrNull()
            host.runOnUiThread {
                val posted = body.has("round")
                if (posted && result != null) prefs.edit().putString("posted",body.getString("round")).apply()
                if (!isAttachedToWindow) return@runOnUiThread
                busy = false
                if (linked != (authenticated && host.serverConfigured() && prefs.getBoolean("playGames",true))) {
                    authenticationChanged(authenticated)
                    return@runOnUiThread
                }
                if (result == null) {
                    message.text = when {
                        deleting -> "We couldn’t confirm that your scores were deleted. Try again or email hello@steale.co."
                        posted -> "Your score is still here. Tap Post score to try again."
                        else -> "We couldn’t load the rankings."
                    }
                    if (!posted && !deleting) retryRankings.visibility = VISIBLE
                    return@runOnUiThread
                }
                if (deleting) {
                    Toast.makeText(host,"Scores deleted",Toast.LENGTH_SHORT).show()
                    refresh()
                    return@runOnUiThread
                }
                if (posted) form.visibility = GONE
                if (result.isEmpty()) {
                    rows.addView(ImageView(host).apply {
                        setImageBitmap(host.assets.open("menu-cup.png").use { android.graphics.BitmapFactory.decodeStream(it) })
                        rotation = -8f
                    },-1,dp(126))
                    rows.addView(text("Claim first place",28).apply {
                        gravity = android.view.Gravity.CENTER
                        minHeight = dp(58)
                    })
                    rows.addView(text("Post a score at the end of a round.",15,android.graphics.Typeface.DEFAULT).apply {
                        gravity = android.view.Gravity.CENTER
                    })
                }
                message.text = if (result.isEmpty()) "" else
                    (if (posted) "Posted · " else "") + "Best score per player"
                for (entry in result) {
                    val mine = entry.mine
                    val row = LinearLayout(host)
                    val name = "#" + entry.rank + "    " + entry.tag + if (mine) " · You" else ""
                    row.addView(text(name,18).apply { if (mine) setTextColor(accent) },LinearLayout.LayoutParams(0,-2,1f))
                    row.addView(text("%,d".format(entry.score),19))
                    row.minimumHeight = dp(44)
                    rows.addView(row)
                }
            }
        }.start()
    }
}
