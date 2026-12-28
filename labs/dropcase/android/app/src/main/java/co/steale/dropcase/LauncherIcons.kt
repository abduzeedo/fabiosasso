package co.steale.dropcase

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.widget.Toast

// Only switch from the explicit Style & icon picker, never on app launch.
internal fun Context.changeLauncherIcon(style: Poster) {
    val aliases = mapOf(Poster.GLOSS to "GlossLauncher", Poster.RELIEF to "ReliefLauncher",
        Poster.PUNCH to "PunchLauncher")
    val flags = PackageManager.DONT_KILL_APP
    val enabled = PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    val disabled = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
    val manager = packageManager
    try {
        val changes = aliases.mapNotNull { (theme, alias) ->
            val component = ComponentName(this, "$packageName.$alias")
            val active = when (val state = manager.getComponentEnabledSetting(component)) {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> theme == Poster.GLOSS
                else -> state == enabled
            }
            if (active == (theme == style)) null else component to if (theme == style) enabled else disabled
        }
        if (changes.isEmpty()) return
        if (Build.VERSION.SDK_INT >= 33) {
            manager.setComponentEnabledSettings(changes.map { (component, state) ->
                PackageManager.ComponentEnabledSetting(component, state, flags)
            })
        } else {
            // Make the new launcher available before removing the old one.
            changes.sortedBy { it.second != enabled }.forEach { (component, state) ->
                manager.setComponentEnabledSetting(component, state, flags)
            }
        }
    } catch (_: RuntimeException) {
        Toast.makeText(this, "Style saved. Tap again to retry the icon change.", Toast.LENGTH_LONG).show()
    }
}

// Android finishes an activity when its launcher alias is disabled. Route the
// shortcut to a separate game task so a style change preserves a paused round.
class IconEntryActivity : android.app.Activity() {
    override fun onCreate(state: android.os.Bundle?) {
        super.onCreate(state)
        startActivity(android.content.Intent(this, MainActivity::class.java)
            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
        finish()
    }
}
