package dev.aras.lingua_scroll

import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Hosts the "ls/asr" channels: phone-side live transcript of the app's own audio (see LiveAsrService). */
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var language = "pt-PT"

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "ls/asr").setMethodCallHandler { call, result ->
            when (call.method) {
                "supported" -> result.success(Build.VERSION.SDK_INT >= 33)
                "start" -> {
                    if (Build.VERSION.SDK_INT < 33) return@setMethodCallHandler result.success(false)
                    language = call.argument<String>("language") ?: "pt-PT"
                    pending = result
                    // the user picks/approves what is captured; only this app's media audio is recorded
                    val mpm = getSystemService(MediaProjectionManager::class.java)
                    @Suppress("DEPRECATION")
                    // "A single app" can't select this app itself, so ask for the whole display (Android 14+);
                    // only the audio is used, no frames are ever captured
                    val i = if (Build.VERSION.SDK_INT >= 34)
                        mpm.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
                    else mpm.createScreenCaptureIntent()
                    startActivityForResult(i, REQ)
                }
                "stop" -> {
                    stopService(Intent(this, LiveAsrService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(engine.dartExecutor.binaryMessenger, "ls/asr/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) { LiveAsrService.sink = sink }
            override fun onCancel(args: Any?) { LiveAsrService.sink = null }
        })
    }

    @Deprecated("startActivityForResult is enough for a one-off consent screen")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ) return
        val ok = resultCode == Activity.RESULT_OK && data != null
        if (ok) {
            startForegroundService(Intent(this, LiveAsrService::class.java)
                .putExtra("code", resultCode).putExtra("data", data).putExtra("language", language))
        }
        pending?.success(ok)
        pending = null
    }

    companion object { const val REQ = 4711 }
}
