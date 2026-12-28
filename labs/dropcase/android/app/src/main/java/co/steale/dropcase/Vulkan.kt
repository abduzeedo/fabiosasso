package co.steale.dropcase

import android.content.Context
import android.content.res.AssetManager
import android.graphics.SurfaceTexture
import android.view.Surface
import android.view.TextureView
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.ArrayBlockingQueue
import kotlin.math.*

class Vulkan(context: Context, val failed: (Throwable) -> Unit) : TextureView(context), TextureView.SurfaceTextureListener {
    companion object { init { System.loadLibrary("dropcase") } }
    private external fun create(surface: Surface, assets: AssetManager): Long
    private external fun render(handle: Long, poster: Int, buffer: ByteBuffer, count: Int): Boolean
    private external fun destroy(handle: Long)

    private val worker = Executors.newSingleThreadExecutor()
    // One frame owned by Vulkan and at most one more prepared by Choreographer.
    private val available = ArrayBlockingQueue<ByteBuffer>(2).apply {
        repeat(2) { add(ByteBuffer.allocateDirect(128 * 18 * 4).order(ByteOrder.nativeOrder())) }
    }
    @Volatile private var generation = 0L
    private var closed = false
    private var handle = 0L
    private var surface: Surface? = null
    @Volatile var ready = false
        private set

    init {
        isOpaque = false
        surfaceTextureListener = this
    }

    private fun release() {
        ready = false
        if (handle != 0L) destroy(handle)
        handle = 0L
        surface?.release()
        surface = null
    }

    private fun attach(texture: SurfaceTexture, w: Int, h: Int) {
        if (closed || w < 1 || h < 1) return
        ready = false
        // A fold or interactive resize can enqueue dozens of intermediate sizes.
        // Only the most recent surface may resume the simulation.
        val request = ++generation
        val density = resources.displayMetrics.density
        val pixels = if (min(w,h) / density >= 600) 2000000f else 1080000f
        val scale = minOf(1f, 2f / density, sqrt(pixels / w / h))
        worker.execute {
            if (request != generation) return@execute
            release()
            try {
                texture.setDefaultBufferSize(max(1,(w * scale).roundToInt()),max(1,(h * scale).roundToInt()))
                val target = Surface(texture)
                target.setFrameRate(60f, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
                surface = target
                handle = create(target,context.assets)
                post { if (request == generation) ready = true }
            } catch (e: Exception) {
                release()
                post { if (request == generation) failed(e) }
            }
        }
    }
    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, w: Int, h: Int) = attach(texture,w,h)
    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, w: Int, h: Int) = attach(texture,w,h)
    private val traceFrames = android.util.Log.isLoggable("DropcaseFrames",android.util.Log.DEBUG)
    private val intervals = LongArray(180)
    private var previous = 0L
    private var sample = 0
    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) {
        if (!traceFrames) return
        val now = System.nanoTime()
        val dt = now - previous
        previous = now
        if (dt > 500_000_000) { sample = 0; return }
        intervals[sample++] = dt
        if (sample == intervals.size) {
            intervals.sort()
            android.util.Log.d("DropcaseFrames","Texture updates mean ${intervals.average()/1e6} ms p95 ${intervals[170]/1e6} ms")
            sample = 0
        }
    }
    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        ++generation
        ready = false
        worker.execute { release(); texture.release() }
        return false
    }
    fun close() {
        ++generation
        closed = true
        surfaceTextureListener = null
        worker.execute { release() }
        worker.shutdown()
    }

    // Never wait for presentation on the input thread.
    fun submit(scene: Scene, s: Stage, screen: Screen, play: Play?, time: Float, reduced: Boolean): Boolean {
        if (!ready || closed) return false
        val request = generation
        val frame = available.poll() ?: return false
        frame.clear()
        val count = scene.write(frame,s,screen,play,time,reduced)
        worker.execute {
            try {
                if (request == generation && handle != 0L && !render(handle,scene.style.ordinal,frame,count)) {
                    ready = false
                    post { if (request == generation) surfaceTexture?.let { if (isAttachedToWindow) attach(it,width,height) } }
                }
            } catch (e: Exception) {
                ready = false
                post { if (request == generation) failed(e) }
            } finally { available.offer(frame) }
        }
        return true
    }
}
