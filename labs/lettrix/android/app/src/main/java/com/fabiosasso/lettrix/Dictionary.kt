package com.fabiosasso.lettrix

import org.json.JSONTokener

// Used only on the loader thread. AAPT expands glossary.gz at build time.
class Glossary(private val assets: android.content.res.AssetManager) {
    private val source by lazy { assets.open("glossary").bufferedReader().use { it.readText() } }
    fun lookup(word: String): Pair<String,String>? = runCatching {
        val key = "\"" + word + "\":"
        val at = source.indexOf(key)
        require(at >= 0)
        val offset = at + key.length
        val entry = JSONTokener(source.substring(offset,minOf(source.length,offset+8192))).nextValue() as org.json.JSONArray
        entry.getString(0) to entry.getString(1)
    }.getOrNull()
}
