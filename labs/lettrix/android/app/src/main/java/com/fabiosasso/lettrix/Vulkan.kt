package com.fabiosasso.lettrix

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
    companion object { init { System.loadLibrary("lettrix") } }
    private external fun create(surface: Surface, assets: AssetManager): Long
    private external fun render(handle: Long, poster: Int, buffer: ByteBuffer, count: Int): Boolean
    private external fun destroy(handle: Long)

    private val worker = Executors.newSingleThreadExecutor()
    // One frame owned by Vulkan and at most one more prepared by Choreographer.
    private val available = ArrayBlockingQueue<ByteBuffer>(2).apply {
        repeat(2) { add(ByteBuffer.allocateDirect(128 * 18 * 4).order(ByteOrder.nativeOrder())) }
    }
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
        if (closed) return
        ready = false
        worker.execute {
            release()
            try {
                val scale = minOf(1f, 2f / resources.displayMetrics.density, sqrt(1080000f / w / h))
                texture.setDefaultBufferSize((w * scale).roundToInt(),(h * scale).roundToInt())
                val target = Surface(texture)
                target.setFrameRate(60f, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
                surface = target
                handle = create(target,context.assets)
                ready = true
            } catch (e: Exception) { post { failed(e) } }
        }
    }
    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, w: Int, h: Int) = attach(texture,w,h)
    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, w: Int, h: Int) = attach(texture,w,h)
    private val traceFrames = android.util.Log.isLoggable("LettrixFrames",android.util.Log.DEBUG)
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
            android.util.Log.d("LettrixFrames","Texture updates mean ${intervals.average()/1e6} ms p95 ${intervals[170]/1e6} ms")
            sample = 0
        }
    }
    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        ready = false
        worker.execute { release(); texture.release() }
        return false
    }
    fun close() {
        closed = true
        surfaceTextureListener = null
        worker.execute { release() }
        worker.shutdown()
    }

    // Never wait for presentation on the input thread.
    fun submit(scene: Scene, s: Stage, screen: Screen, play: Play?, time: Float, reduced: Boolean): Boolean {
        if (!ready || closed) return false
        val frame = available.poll() ?: return false
        frame.clear()
        val count = scene.write(frame,s,screen,play,time,reduced)
        worker.execute {
            try {
                if (handle != 0L && !render(handle,scene.style.ordinal,frame,count)) {
                    ready = false
                    post { surfaceTexture?.let { if (isAttachedToWindow) attach(it,width,height) } }
                }
            } catch (e: Exception) {
                ready = false
                post { failed(e) }
            } finally { available.offer(frame) }
        }
        return true
    }
}
