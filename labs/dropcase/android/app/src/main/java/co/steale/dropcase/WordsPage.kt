package co.steale.dropcase

import android.app.Activity
import android.content.Context
import android.graphics.*
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.text.Editable
import android.text.TextWatcher
import android.view.*
import android.view.inputmethod.EditorInfo
import android.widget.*
import java.util.concurrent.ExecutorService
import kotlin.math.roundToInt

fun Poster.displayFace(context: Context): Typeface =
    Typeface.createFromAsset(context.assets,name.lowercase() + ".ttf")

abstract class ReadingPage(host: Activity, protected val poster: Poster) : FrameLayout(host) {
    protected val face by lazy { poster.displayFace(context) }
    protected val ink get() = opaque(poster.ink)
    protected val accent get() = when (poster) {
        Poster.GLOSS -> opaque(0xb33215)
        Poster.RELIEF -> opaque(0x226970)
        Poster.PUNCH -> ink
    }
    protected val hairline get() = poster.ink or 0x30000000
    protected fun dp(n: Int) = (resources.displayMetrics.density*n).roundToInt()
    protected fun text(label: String,size: Int,font: Typeface = face) = TextView(context).apply {
        text = label
        textSize = size.toFloat()
        typeface = font
        setTextColor(ink)
        gravity = Gravity.CENTER_VERTICAL
    }
    protected fun action(label: String,click: () -> Unit) = text(label,17).apply {
        minHeight = dp(46)
        isFocusable = true
        setOnClickListener { click() }
        accessibilityDelegate = object : View.AccessibilityDelegate() {
            override fun onInitializeAccessibilityNodeInfo(host: View,info: android.view.accessibility.AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(host,info)
                info.className = Button::class.java.name
            }
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = minOf(dp(540), MeasureSpec.getSize(widthMeasureSpec))
        for (index in 0 until childCount) getChildAt(index).layoutParams.width = width
        super.onMeasure(widthMeasureSpec,heightMeasureSpec)
    }

    protected fun title(label: String) = text(label,54).apply {
        setPadding(0,0,0,dp(14))
        if (poster == Poster.PUNCH) {
            text = label.uppercase()
            setTextColor(opaque(poster.key))
            setShadowLayer(.01f,-dp(3).toFloat(),dp(3).toFloat(),ink)
        }
    }

    protected lateinit var tabs: LinearLayout
    protected lateinit var page: LinearLayout
    protected fun header(name: String, labels: List<String>, back: () -> Unit,
                         extra: TextView?, backText: String = "‹  Back", select: (Int) -> Unit) {
        setBackgroundColor(opaque(poster.paper))
        isClickable = true
        page = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24),0,dp(24),0)
            isFocusableInTouchMode = true
        }
        addView(page,FrameLayout.LayoutParams(minOf(dp(540),resources.displayMetrics.widthPixels),-1,Gravity.CENTER_HORIZONTAL))
        val bar = LinearLayout(context)
        bar.addView(action(backText,back),LinearLayout.LayoutParams(0,-2,1f))
        if (extra != null) bar.addView(extra)
        page.addView(bar)
        page.addView(title(name))
        tabs = LinearLayout(context)
        labels.forEachIndexed { i,label ->
            tabs.addView(action(label) { select(i) }.apply {
                gravity = Gravity.CENTER
                setSingleLine()
                setAutoSizeTextTypeUniformWithConfiguration(12,17,1,android.util.TypedValue.COMPLEX_UNIT_SP)
            },LinearLayout.LayoutParams(0,dp(46),1f))
        }
        page.addView(tabs)
    }

    protected fun underline(index: Int) {
        repeat(tabs.childCount) { i ->
            val item = tabs.getChildAt(i) as TextView
            item.isSelected = i == index
            val rule = ColorDrawable(if (item.isSelected) accent else hairline)
            item.background = android.graphics.drawable.LayerDrawable(arrayOf(rule)).apply {
                setLayerGravity(0,Gravity.BOTTOM or Gravity.FILL_HORIZONTAL)
                setLayerHeight(0,dp(if (item.isSelected) 3 else 1))
            }
        }
    }
}

class WordsPage(private val host: Activity, poster: Poster,
                private val loader: ExecutorService, private val glossary: Glossary,
                private val lexicon: List<String>, private val found: List<String>,
                private val saved: () -> List<String>, private val close: () -> Unit) : ReadingPage(host,poster) {
    private lateinit var search: EditText
    private lateinit var list: ListView
    private lateinit var caption: TextView
    private lateinit var more: TextView
    private var section = 0
    private var limit = 30
    private var revision = 0
    private var credits: View? = null
    private val cache = android.util.LruCache<String,Pair<String,String>>(192)
    init {
        header("Words",listOf("This round","Collection","Dictionary"),::back,action("Sources",::sources),select = ::select)
        search = EditText(context).apply {
            setSingleLine()
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            textSize = 16f
            setTextColor(ink)
            setHintTextColor(poster.ink or 0x99000000.toInt())
            background = GradientDrawable().apply {
                cornerRadius = dp(minOf(12,poster.radius.toInt())).toFloat()
                setColor(poster.ink or 0x11000000)
            }
            setPadding(dp(14),0,dp(14),0)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable?) { limit = 30; update() }
            })
        }
        page.addView(search,LinearLayout.LayoutParams(-1,dp(48)).apply { topMargin = dp(16) })
        caption = text("",15,Typeface.DEFAULT).apply { setPadding(0,dp(18),0,dp(6)) }
        page.addView(caption)
        more = action("Show more") { limit += 30; update() }.apply { setTextColor(accent) }
        list = ListView(context).apply {
            isVerticalScrollBarEnabled = false
            divider = ColorDrawable(hairline)
            dividerHeight = dp(1)
            addFooterView(more,null,false)
            selector = ColorDrawable(Color.TRANSPARENT)
        }
        page.addView(list,LinearLayout.LayoutParams(-1,0,1f))
        select(0)
    }

    private fun select(index: Int) {
        section = index
        limit = 30
        host.window.insetsController?.hide(WindowInsets.Type.ime())
        page.requestFocus()
        underline(index)
        search.visibility = if (index == 0) View.GONE else View.VISIBLE
        search.hint = if (index == 1) "Search saved words" else "Search the dictionary"
        if (search.text.isEmpty()) update() else search.text.clear()
    }

    private fun visible(word: String) = !glossary.hides(word) && lexicon.binarySearch(word) >= 0

    internal fun refreshWords() = update()

    private fun update() {
        val token = ++revision
        val prefix = search.text.toString().trim().uppercase()
        val tab = section
        val count = limit
        loader.execute {
            val items = when {
                tab == 0 -> found.filter(::visible)
                tab == 1 -> saved().filter { it.contains(prefix) && visible(it) }
                prefix.isEmpty() -> listOf("JELLY","BOUNCE","TYPE").filter(::visible)
                else -> {
                    val pos = lexicon.binarySearch(prefix)
                    val start = if (pos < 0) -pos-1 else pos
                    lexicon.subList(start, lexicon.size).asSequence().takeWhile { it.startsWith(prefix) }
                        .filterNot(glossary::hides).take(count + 1).toList()
                }
            }
            val message = when {
                items.isEmpty() && prefix.isNotEmpty() -> "No matches"
                items.isEmpty() -> (if (tab == 0) "No words yet" else "No saved words yet") +
                    "\nWords you clear will appear here."
                tab == 2 && prefix.isEmpty() -> number(lexicon.size) + " playable words"
                else -> ""
            }
            host.runOnUiThread {
                if (!isAttachedToWindow || revision != token) return@runOnUiThread
                caption.text = message
                caption.visibility = if (message.isEmpty()) View.GONE else View.VISIBLE
                val empty = items.isEmpty() && prefix.isEmpty()
                more.visibility = if (empty || tab == 2 && items.size > count) View.VISIBLE else View.GONE
                more.text = if (empty) "Explore dictionary" else "Show more"
                more.setOnClickListener { if (empty) select(2) else { limit += 30; update() } }
                list.adapter = Entries(if (tab == 2) items.take(count) else items)
                if (tab == 2 && count > 30) list.setSelection(count-30)
            }
        }
    }

    private inner class Entries(val words: List<String>) : BaseAdapter() {
        override fun getCount() = words.size
        override fun getItem(position: Int) = words[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun isEnabled(position: Int) = false
        override fun getView(position: Int,convertView: View?,parent: ViewGroup): View {
            val row = convertView as? Entry ?: Entry()
            row.bind(words[position])
            return row
        }
    }

    private inner class Entry : LinearLayout(host) {
        val word = text("",28).apply { setTextColor(accent) }
        val part = text("",12,Typeface.MONOSPACE)
        val body = text("",16,Typeface.DEFAULT).apply { setLineSpacing(dp(2).toFloat(),1f) }
        init {
            orientation = VERTICAL
            setPadding(0,dp(14),0,dp(18))
            val head = LinearLayout(context)
            head.addView(word,LayoutParams(0,-2,1f))
            head.addView(part)
            addView(head)
            addView(body)
        }
        fun bind(value: String) {
            if (word.text == value) return
            word.text = value
            part.text = ""
            body.text = "…"
            fun show(data: Pair<String,String>) {
                if (word.text != value || glossary.hides(value)) return
                part.text = data.first
                body.text = data.second
            }
            cache.get(value)?.let { show(it); return }
            loader.execute {
                val data = glossary.lookup(value) ?: ("" to "No definition in WordNet.")
                cache.put(value,data)
                host.runOnUiThread { if (isAttachedToWindow) show(data) }
            }
        }
    }

    private fun sources() {
        host.window.insetsController?.hide(WindowInsets.Type.ime())
        val content = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(action("‹  Back",::back))
            addView(title("Sources"))
            val rows = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
            rows.addView(text("Definitions come from WordNet 3.1. You can still play words that have no definition.",17,Typeface.DEFAULT).apply {
                setPadding(0,0,0,dp(24))
            })
            fun source(label: String,subtitle: String,file: String) {
                rows.addView(View(context).apply { setBackgroundColor(hairline) },-1,dp(1))
                val body = text("",14,Typeface.DEFAULT).apply {
                    setLineSpacing(dp(4).toFloat(),1f)
                    setTextIsSelectable(true)
                    setPadding(0,0,0,dp(16))
                    visibility = View.GONE
                }
                val heading = text(label,24).apply { setTextColor(accent) }
                val button = LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(0,dp(16),0,dp(16))
                    addView(heading)
                    addView(text(subtitle,15,Typeface.DEFAULT))
                    isFocusable = true
                }
                fun update() {
                    val open = body.visibility == View.VISIBLE
                    heading.text = label + if (open) "   −" else "   +"
                    button.contentDescription = label + if (open) ", expanded" else ", collapsed"
                }
                button.setOnClickListener {
                    if (body.text.isEmpty()) body.text = context.assets.open(file).bufferedReader().use { it.readText() }
                    android.transition.TransitionManager.beginDelayedTransition(rows)
                    body.visibility = if (body.visibility == View.GONE) View.VISIBLE else View.GONE
                    update()
                }
                update()
                rows.addView(button)
                rows.addView(body)
            }
            source("Privacy","Offline play and optional rankings","dropcase-privacy.txt")
            source("WordNet 3.1","Princeton University","wordnet-LICENSE.txt")
            source("Word list","Sindre Sorhus · MIT license","words-LICENSE.txt")
            source("Fredoka","Gloss · SIL Open Font License","fredoka-LICENSE.txt")
            source("Barlow Semi Condensed","Relief · SIL Open Font License","barlow-semi-condensed-LICENSE.txt")
            source("Anton","Punch · SIL Open Font License","anton-LICENSE.txt")
            source("Three.js","Letter geometry · MIT license","three-LICENSE.txt")
            rows.addView(action("Android library notices") {
                // Use recycled rows instead of measuring a single megabyte-long TextView.
                val chunks = context.assets.open("runtime-notices.txt").bufferedReader().useLines { lines ->
                    lines.chunked(25).map { it.joinToString("\n") }.toList()
                }
                val list = android.widget.ListView(context).apply {
                    divider = null
                    adapter = android.widget.ArrayAdapter(context, android.R.layout.simple_list_item_1, chunks)
                }
                android.app.AlertDialog.Builder(context).setTitle("Library notices")
                    .setView(list).setPositiveButton("Done", null).show()
            })
            addView(ScrollView(context).apply { addView(rows) })
        }
        page.visibility = View.GONE
        credits = content
        content.setPadding(dp(24),0,dp(24),0)
        (page.parent as FrameLayout).addView(content,page.layoutParams)
    }

    fun back() {
        val current = credits ?: run {
            host.window.insetsController?.hide(WindowInsets.Type.ime())
            close()
            return
        }
        (page.parent as FrameLayout).removeView(current)
        credits = null
        page.visibility = View.VISIBLE
    }
}
