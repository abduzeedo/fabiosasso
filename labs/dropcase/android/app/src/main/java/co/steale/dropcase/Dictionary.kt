package co.steale.dropcase

import android.content.Context
import org.json.JSONObject
import org.json.JSONTokener
import java.net.URL
import javax.net.ssl.HttpsURLConnection

// Used only on the loader thread. AAPT expands glossary.gz at build time.
class Glossary(context: Context) {
    private val assets = context.assets
    private val prefs = context.getSharedPreferences("word_display_policy", Context.MODE_PRIVATE)
    @Volatile private var policy = parse(prefs.getString("last_valid", null))

    fun hides(word: String): Boolean = policy?.hiddenWords?.contains(word) == true

    // Called on a background thread. Keep the last valid rules if the host is
    // offline or returns an older revision, redirect, or invalid response.
    fun refreshDisplayPolicy(): Boolean = runCatching {
        val url = URL("https://steale.co/dropcase/word-rules.json")
        val connection = url.openConnection() as HttpsURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 4000
            connection.readTimeout = 4000
            connection.useCaches = false
            if (connection.responseCode != 200 ||
                connection.contentType?.substringBefore(';')?.trim() != "application/json" ||
                connection.contentLength > maximumBytes) return false
            val bytes = connection.inputStream.use {
                val deadline = android.os.SystemClock.elapsedRealtime() + 4000
                val result = ByteArray(maximumBytes + 1)
                var offset = 0
                while (offset < result.size) {
                    if (android.os.SystemClock.elapsedRealtime() >= deadline) return false
                    val count = it.read(result, offset, result.size - offset)
                    if (count < 0) break
                    offset += count
                }
                if (offset > maximumBytes) return false
                result.decodeToString(endIndex = offset, throwOnInvalidSequence = true)
            }
            val fresh = parse(bytes) ?: return false
            synchronized(this) {
                if (fresh.revision <= (policy?.revision ?: 0)) return false
                prefs.edit().putString("last_valid", bytes).apply()
                policy = fresh
            }
            true
        } finally {
            connection.disconnect()
        }
    }.getOrDefault(false)

    private data class Policy(val revision: Int, val hiddenWords: Set<String>)

    private fun parse(raw: String?): Policy? = runCatching {
        if (raw == null || raw.toByteArray().size > maximumBytes) return null
        val json = JSONObject(raw)
        if (json.get("version") != 1) return null
        val revision = json.get("revision") as? Int ?: return null
        if (revision < 1) return null
        val entries = json.getJSONArray("hiddenWords")
        if (entries.length() > 512) return null
        val hidden = buildSet {
            for (i in 0 until entries.length()) {
                val word = entries.get(i) as? String ?: return null
                if (word.length !in 1..32 || word.any { it !in 'A'..'Z' }) return null
                add(word)
            }
        }
        Policy(revision, hidden)
    }.getOrNull()

    private companion object {
        const val maximumBytes = 32_768
    }

    private val source by lazy { assets.open("glossary").bufferedReader().use { it.readText() } }
    fun lookup(word: String): Pair<String,String>? = runCatching {
        if (hides(word)) return null
        val key = "\"" + word + "\":"
        val at = source.indexOf(key)
        require(at >= 0)
        val offset = at + key.length
        val entry = JSONTokener(source.substring(offset,minOf(source.length,offset+8192))).nextValue() as org.json.JSONArray
        entry.getString(0) to entry.getString(1)
    }.getOrNull()
}
