package com.fabiosasso.lettrix

import android.app.Activity
import android.text.InputFilter
import android.text.InputType
import android.widget.*
import com.google.android.gms.games.PlayGames
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

class RankingsPage(private val host: Activity, poster: Poster, private val config: JSONObject,
                   private val round: Round?, target: String, val back: () -> Unit) : ReadingPage(host,poster) {
    private val prefs = host.getSharedPreferences("lettrix",0)
    private val guest = prefs.getString("guest",null) ?: UUID.randomUUID().toString().also {
        prefs.edit().putString("guest",it).apply()
    }
    private val rows = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
    private val message = text("",15)
    private val form = LinearLayout(host)
    private val tag = EditText(host).apply {
        hint = "Tag or initials"
        typeface = face
        setTextColor(ink)
        setHintTextColor(poster.ink or 0x88000000.toInt())
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        filters = arrayOf(InputFilter.LengthFilter(12),InputFilter.AllCaps())
        setText(prefs.getString("tag",""))
    }
    private var linked = prefs.getBoolean("playGames",false)
    private var tab = if (round?.challenge == true) 2 else 0
    private var busy = false
    private val connect = action(if (linked) "Use guest" else "Play Games") {
        if (!busy) {
            if (linked) setLinked(false)
            else if (host.getString(R.string.games_project_id) == "0" || host.getString(R.string.games_web_client) == "unconfigured")
                message.text = "Play Games isn’t configured in this build. Guest scores are available."
            else {
                busy = true
                PlayGames.getGamesSignInClient(host).signIn().addOnCompleteListener(host) {
                    busy = false
                    if (isAttachedToWindow && it.isSuccessful && it.result.isAuthenticated) setLinked(true)
                    else message.text = "Couldn’t connect to Play Games."
                }
            }
        }
    }
    private val hint = text("Mystery word · " + config.getJSONObject("clues").getString(target) + " · " + target.length + " letters",18)
    init {
        header("Rankings",listOf("All time","Today","Daily"),back,connect) {
            if (!busy) { tab = it; refresh() }
        }
        val content = LinearLayout(host).apply { orientation = LinearLayout.VERTICAL }
        page.addView(ScrollView(host).apply { addView(content) })
        content.addView(hint.apply {
            setTextColor(accent)
            minHeight = dp(56)
        })
        if (round != null && round.score > 0 && prefs.getString("posted","") != round.roundID) {
            content.addView(text("Your score · %,d".format(round.score),23))
            form.addView(tag,LinearLayout.LayoutParams(0,-2,1f))
            form.addView(action("Post score") { refresh(true) })
            content.addView(form)
            content.addView(text("Your tag and score will be public.",14))
        }
        message.minHeight = dp(44)
        content.addView(message)
        content.addView(rows)
        page.requestFocus()
        post { refresh() }
    }
    private fun setLinked(value: Boolean) {
        linked = value
        prefs.edit().putBoolean("playGames",value).apply()
        connect.text = if (value) "Use guest" else "Play Games"
        refresh()
    }
    private fun refresh(submit: Boolean = false) {
        if (busy) return
        if (submit && round != null && (tab == 2) != round.challenge) tab = if (round.challenge) 2 else 0
        val body = JSONObject().put("guest",guest).put("today",tab != 0).put("challenge",tab == 2)
        if (submit && round != null) {
            val name = tag.text.toString().uppercase()
            if (!name.matches(Regex("[A-Z0-9_]{1,12}"))) {
                message.text = "Use 1–12 letters, numbers or underscores."
                return
            }
            body.put("round",round.roundID).put("tag",name).put("score",round.score)
                .put("day",round.day).put("moves",round.moves.toString())
        }
        busy = true
        underline(tab)
        hint.visibility = if (tab == 2) VISIBLE else GONE
        rows.removeAllViews()
        message.text = if (submit) "Posting…" else "Loading…"
        if (!linked) send(body)
        else PlayGames.getGamesSignInClient(host).requestServerSideAccess(host.getString(R.string.games_web_client),false)
            .addOnCompleteListener(host) {
                if (!isAttachedToWindow) return@addOnCompleteListener
                if (it.isSuccessful) send(body.put("auth",JSONObject().put("provider","google").put("code",it.result)))
                else { busy = false; message.text = "Reconnect Play Games or use guest." }
            }
    }
    private fun send(body: JSONObject) {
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
                    JSONArray(http.inputStream.bufferedReader().use { it.readText() })
                } finally { http.disconnect() }
            }.getOrNull()
            host.runOnUiThread {
                val posted = body.has("round")
                if (posted && result != null) prefs.edit().putString("posted",body.getString("round"))
                    .putString("tag",body.getString("tag")).apply()
                if (!isAttachedToWindow) return@runOnUiThread
                busy = false
                if (result == null) {
                    message.text = if (posted) "Couldn’t post. Try again." else "Rankings unavailable. Tap a tab to retry."
                    return@runOnUiThread
                }
                if (posted) {
                    tag.clearFocus()
                    host.window.insetsController?.hide(android.view.WindowInsets.Type.ime())
                    form.visibility = GONE
                }
                if (result.length() == 0) {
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
                message.text = if (result.length() == 0) "" else
                    (if (posted) "Posted · " else "") + "Best score per player"
                repeat(result.length()) { i ->
                    val entry = result.getJSONObject(i)
                    val mine = entry.getBoolean("mine")
                    val row = LinearLayout(host)
                    val name = "#" + entry.getInt("rank") + "    " + entry.getString("tag") + if (mine) " · You" else ""
                    row.addView(text(name,18).apply { if (mine) setTextColor(accent) },LinearLayout.LayoutParams(0,-2,1f))
                    row.addView(text("%,d".format(entry.getInt("score")),19))
                    row.minimumHeight = dp(44)
                    rows.addView(row)
                }
            }
        }.start()
    }
}
