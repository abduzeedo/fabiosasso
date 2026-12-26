package com.fabiosasso.lettrix

import android.hardware.*
import kotlin.math.*

class DeviceWobble(private val manager: SensorManager) : SensorEventListener {
    private val gyro = FloatArray(3)
    private val accel = FloatArray(3)
    private var enabled = false
    private var x = 0f
    private var y = 0f
    private var vx = 0f
    private var vy = 0f

    fun enable(on: Boolean) {
        if (on == enabled) return
        enabled = on
        if (on) {
            for (type in listOf(Sensor.TYPE_GYROSCOPE,Sensor.TYPE_LINEAR_ACCELERATION)) {
                manager.getDefaultSensor(type)?.let { manager.registerListener(this,it,16667) }
            }
        } else {
            manager.unregisterListener(this)
            gyro.fill(0f)
            accel.fill(0f)
            x = 0f
            y = 0f
            vx = 0f
            vy = 0f
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    override fun onSensorChanged(event: SensorEvent) {
        if (!enabled) return
        event.values.copyInto(if (event.sensor.type == Sensor.TYPE_GYROSCOPE) gyro else accel,0,0,3)
    }

    // Four short steps keep the spring stable during a slow frame.
    fun step(dt: Float): Boolean {
        if (!enabled) return false
        val tx = (-accel[0]*.143f + gyro[1]*.17f - gyro[2]*.18f).coerceIn(-1f,1f)
        val ty = (accel[1]*.143f + gyro[0]*.17f - accel[2]*.043f).coerceIn(-1f,1f)
        val h = min(.05f,dt)/4
        repeat(4) {
            vx += ((tx-x)*625-vx*15)*h
            vy += ((ty-y)*625-vy*15)*h
            x += vx*h
            y += vy*h
        }
        return abs(x)+abs(y) > .005f || abs(vx)+abs(vy) > .1f
    }

    fun apply(p: Pose, index: Int, unit: Float) {
        val gain = .78f + (index*7%5)*.055f
        val dx = x.coerceIn(-1f,1f)*gain
        val dy = y.coerceIn(-1f,1f)*gain
        p.x += dx*unit*.12f
        p.y += (dy*.09f-abs(dx)*.06f)*unit
        p.roll += dx*.22f + dy*(if(index%2 == 0) .13f else -.13f)
        p.ry += dx*.31f
        p.rx -= dy*.27f
    }
}
