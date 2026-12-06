package app.skyglide

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.SoundPool
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), SensorEventListener, EventChannel.StreamHandler {
    private val sensors by lazy { getSystemService(Context.SENSOR_SERVICE) as SensorManager }
    private val prefs by lazy { getSharedPreferences("skyglide", Context.MODE_PRIVATE) }
    private var events: EventChannel.EventSink? = null
    private var audio: SoundPool? = null
    private val storyStreams = mutableSetOf<Int>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val pool = SoundPool.Builder().setMaxStreams(6).setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        ).build()
        audio = pool
        val cues = mapOf("pass" to pool.load(this, R.raw.pass, 1),
            "feather" to pool.load(this, R.raw.feather, 1), "stop" to pool.load(this, R.raw.landing, 1),
            "shield" to pool.load(this, R.raw.shield, 1), "shatter" to pool.load(this, R.raw.shatter, 1),
            "chapter" to pool.load(this, R.raw.chapter, 1),
            "boss_roar" to pool.load(this, R.raw.boss_roar, 1),
            "hurt" to pool.load(this, R.raw.hurt, 1),
            "chick_pop" to pool.load(this, R.raw.chick_pop, 1),
            "ice" to pool.load(this, R.raw.ice, 1),
            "zap" to pool.load(this, R.raw.zap, 1),
            "boom" to pool.load(this, R.raw.boom, 1),
            "victory" to pool.load(this, R.raw.victory, 1),
            "nest_call" to pool.load(this, R.raw.nest_call, 1),
            "wing_gust" to pool.load(this, R.raw.wing_gust, 1),
            "wind_theme" to pool.load(this, R.raw.wind_theme, 1),
            "home_call" to pool.load(this, R.raw.home_call, 1),
            "theme_dawn" to pool.load(this, R.raw.theme_dawn, 1),
            "theme_loss" to pool.load(this, R.raw.theme_loss, 1),
            "theme_vow" to pool.load(this, R.raw.theme_vow, 1),
            "theme_reunion" to pool.load(this, R.raw.theme_reunion, 1),
            "memory_chime" to pool.load(this, R.raw.memory_chime, 1),
            "calls_two" to pool.load(this, R.raw.calls_two, 1),
            "call_last" to pool.load(this, R.raw.call_last, 1),
            "parent_calls" to pool.load(this, R.raw.parent_calls, 1))
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "skyglide/tilt").setStreamHandler(this)
        MethodChannel(messenger, "skyglide/game").setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(mapOf("best" to prefs.getInt("best", 0), "sound" to prefs.getBoolean("sound", true),
                    "featherBalance" to prefs.getInt("featherBalance", 0),
                    "storyProgress" to prefs.getInt("storyProgress", 0),
                    "memoryProgress" to prefs.getInt("memoryProgress", 0),
                    "discoveredBirds" to prefs.getStringSet("discoveredBirds", emptySet()).orEmpty().toList()))
                "discoverBird" -> {
                    val known = prefs.getStringSet("discoveredBirds", emptySet()).orEmpty()
                    prefs.edit().putStringSet("discoveredBirds", known + (call.arguments as String)).apply()
                    result.success(null)
                }
                "storyProgress" -> {
                    val chapter = (call.arguments as Number).toInt().coerceIn(0, 2)
                    prefs.edit().putInt("storyProgress", maxOf(chapter, prefs.getInt("storyProgress", 0))).apply()
                    result.success(null)
                }
                "memoryProgress" -> {
                    val guardian = (call.arguments as Number).toInt().coerceIn(0, 14)
                    prefs.edit().putInt("memoryProgress", maxOf(guardian, prefs.getInt("memoryProgress", 0))).apply()
                    result.success(null)
                }
                "featherBalance" -> {
                    prefs.edit().putInt("featherBalance", (call.arguments as Number).toInt()).apply()
                    result.success(null)
                }
                "best" -> {
                    prefs.edit().putInt("best", maxOf(prefs.getInt("best", 0), (call.arguments as Number).toInt())).apply()
                    result.success(null)
                }
                "sound" -> {
                    prefs.edit().putBoolean("sound", call.arguments as Boolean).apply()
                    result.success(null)
                }
                "cue" -> {
                    cues[call.arguments as String]?.let { pool.play(it, .65f, .65f, 1, 0, 1f) }
                    result.success(null)
                }
                "storyCue" -> {
                    cues[call.arguments as String]?.let {
                        val stream = pool.play(it, .65f, .65f, 1, 0, 1f)
                        if (stream != 0) storyStreams.add(stream)
                    }
                    result.success(null)
                }
                "storyAudio" -> {
                    when (call.arguments) {
                        "pause" -> storyStreams.forEach(pool::pause)
                        "resume" -> storyStreams.forEach(pool::resume)
                        "stop" -> { storyStreams.forEach(pool::stop); storyStreams.clear() }
                    }
                    result.success(null)
                }
                "awake" -> {
                    if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        onCancel(null)
        events = sink
        for (type in intArrayOf(Sensor.TYPE_GRAVITY, Sensor.TYPE_ACCELEROMETER)) {
            val sensor = sensors.getDefaultSensor(type) ?: continue
            if (sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)) return
        }
        sink.error("unavailable", "Tilt sensor unavailable", null)
    }

    override fun onSensorChanged(event: SensorEvent) {
        events?.success(listOf(event.timestamp / 1_000_000L,
            event.values[1].toDouble(), event.values[2].toDouble()))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        events = null
    }
    override fun onStop() {
        onCancel(null)
        super.onStop()
    }
    override fun onDestroy() {
        onCancel(null)
        audio?.release()
        super.onDestroy()
    }
}
