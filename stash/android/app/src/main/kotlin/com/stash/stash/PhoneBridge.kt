package com.stash.stash

import android.app.Activity
import android.graphics.Bitmap
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.RingtoneManager
import android.net.Uri
import android.view.Surface
import android.view.WindowManager
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.sqrt

/** Small things only Android can do. Nothing here uses the internet. */
class PhoneBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val worker = Executors.newSingleThreadExecutor()
    private var video: StoryVideo? = null

    init {
        MethodChannel(messenger, "stash/phone").setMethodCallHandler { call, result ->
            when (call.method) {
                "readText" -> readText(call.arguments as String, result)
                "keepAwake" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) activity.window.addFlags(flag)
                    else activity.window.clearFlags(flag)
                    result.success(null)
                }
                "ding" -> {
                    val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    RingtoneManager.getRingtone(activity, sound)?.play()
                    result.success(null)
                }
                "videoStart" -> later(result) {
                    video?.cancel()
                    video = StoryVideo(
                        call.argument("path")!!, call.argument("width")!!,
                        call.argument("height")!!, call.argument("fps")!!,
                    )
                }
                "videoFrame" -> later(result) { video!!.add(call.arguments as ByteArray) }
                "videoEnd" -> later(result) { video!!.finish(); video = null }
                "videoCancel" -> later(result) { video?.cancel(); video = null }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "stash/shake").setStreamHandler(Shakes(activity))
    }

    private fun later(result: MethodChannel.Result, work: () -> Unit) = worker.execute {
        val error = runCatching(work).exceptionOrNull()
        activity.runOnUiThread {
            if (error == null) result.success(null)
            else result.error("video", error.toString(), null)
        }
    }

    /** Every line with its place in the picture, so the app can put them in order. */
    private fun readText(path: String, result: MethodChannel.Result) {
        try {
            val picture = InputImage.fromFilePath(activity, Uri.fromFile(File(path)))
            val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            reader.process(picture)
                .addOnSuccessListener { found ->
                    result.success(found.textBlocks.flatMap { it.lines }.mapNotNull { line ->
                        line.boundingBox?.let {
                            mapOf("text" to line.text, "left" to it.left, "top" to it.top, "bottom" to it.bottom)
                        }
                    })
                }
                .addOnFailureListener { result.error("read", it.toString(), null) }
                .addOnCompleteListener { reader.close() }
        } catch (error: Exception) {
            result.error("read", error.toString(), null)
        }
    }
}

/** Two hard jolts within a second are a shake; a bump or a step is not. */
private class Shakes(activity: Activity) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = activity.getSystemService(SensorManager::class.java)
    private var sink: EventChannel.EventSink? = null
    private var jolt = 0L
    private var told = 0L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
        }
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(event: SensorEvent) {
        val (x, y, z) = event.values
        val force = sqrt(x * x + y * y + z * z) / SensorManager.GRAVITY_EARTH
        val now = System.currentTimeMillis()
        // ponytail: one threshold for all phones; raise it if pockets set it off
        if (force < 2.5f || now - jolt < 150) return
        if (now - jolt < 1000 && now - told > 2000) {
            told = now
            sink?.success(null)
        }
        jolt = now
    }
}

/** Turns pictures into an MP4 with the phone's own video encoder. */
private class StoryVideo(private val path: String, width: Int, height: Int, private val fps: Int) {
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
    private val surface: Surface
    private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val picture = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    private val info = MediaCodec.BufferInfo()
    private var track = -1
    private var written = 0L

    init {
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, 5_000_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        surface = codec.createInputSurface()
        codec.start()
    }

    fun add(pixels: ByteArray) {
        picture.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
        val canvas = surface.lockHardwareCanvas()
        try {
            canvas.drawBitmap(picture, 0f, 0f, null)
        } finally {
            surface.unlockCanvasAndPost(canvas)
        }
        drain(false)
    }

    fun finish() {
        codec.signalEndOfInputStream()
        drain(true)
        check(written > 0) { "nothing was recorded" }
        muxer.stop()
        release()
    }

    fun cancel() {
        runCatching { release() }
        File(path).delete()
    }

    private fun release() {
        runCatching { codec.stop() }
        codec.release()
        surface.release()
        muxer.release()
    }

    private fun drain(toEnd: Boolean) {
        val giveUp = System.currentTimeMillis() + 10_000
        while (true) {
            val i = codec.dequeueOutputBuffer(info, 10_000)
            if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.outputFormat)
                muxer.start()
            } else if (i >= 0) {
                val isSetup = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                if (info.size > 0 && !isSetup && track >= 0) {
                    // Frames are drawn slower than they play, so time is counted.
                    info.presentationTimeUs = written++ * 1_000_000 / fps
                    muxer.writeSampleData(track, codec.getOutputBuffer(i)!!, info)
                }
                codec.releaseOutputBuffer(i, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            } else if (!toEnd) {
                return
            }
            check(System.currentTimeMillis() < giveUp) { "the encoder stopped answering" }
        }
    }
}
