package dev.aras.lingua_scroll

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.EventChannel
import java.io.IOException

/**
 * Live transcript for streams without captions: captures this app's own media audio (AudioPlaybackCapture,
 * user-approved MediaProjection) and pipes it into Android's speech recognizer (Android 13+ EXTRA_AUDIO_SOURCE).
 * Free, no microphone, nothing leaves the phone except what the system recognizer itself does.
 * Events to Flutter: {"partial": text} | {"final": text} | {"error": code}.
 */
class LiveAsrService : Service() {
    private var projection: MediaProjection? = null
    private var record: AudioRecord? = null
    private var recognizer: SpeechRecognizer? = null
    private var pipe: Array<ParcelFileDescriptor>? = null
    private var pump: Thread? = null
    @Volatile private var running = false
    private val main = Handler(Looper.getMainLooper())
    private var language = "pt-PT"
    private var useDefault = false // on-device recognizer lacks the language: use the phone's default one

    override fun onBind(intent: Intent?): IBinder? = null

    @SuppressLint("MissingPermission") // RECORD_AUDIO is granted before the Dart side calls start
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || running) return START_NOT_STICKY
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("asr", "Live transcript", NotificationManager.IMPORTANCE_LOW))
        val n = Notification.Builder(this, "asr").setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("Transcribing the live stream").setOngoing(true).build()
        startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)

        language = intent.getStringExtra("language") ?: "pt-PT"
        @Suppress("DEPRECATION")
        val data = intent.getParcelableExtra<Intent>("data") ?: return stop()
        val mpm = getSystemService(MediaProjectionManager::class.java)
        val p = mpm.getMediaProjection(intent.getIntExtra("code", 0), data) ?: return stop()
        projection = p
        p.registerCallback(object : MediaProjection.Callback() { override fun onStop() { stopSelf() } }, main)

        val cfg = AudioPlaybackCaptureConfiguration.Builder(p)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        val fmt = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE)
            .setChannelMask(AudioFormat.CHANNEL_IN_MONO).build()
        val rec = try {
            AudioRecord.Builder().setAudioFormat(fmt).setBufferSizeInBytes(RATE * 2).setAudioPlaybackCaptureConfig(cfg).build()
        } catch (e: Exception) {
            send("error", "capture"); return stop()
        }
        record = rec
        running = true
        rec.startRecording()
        listen()
        return START_NOT_STICKY
    }

    private fun stop(): Int { stopSelf(); return START_NOT_STICKY }

    /** One recognition session reading from a fresh pipe; restarted whenever the recognizer ends one. */
    private fun listen() {
        if (!running) return
        closePipe()
        val pp = ParcelFileDescriptor.createPipe()
        pipe = pp
        val out = ParcelFileDescriptor.AutoCloseOutputStream(pp[1])
        pump = Thread {
            val buf = ByteArray(3200) // 100 ms
            try {
                while (running) {
                    val n = record?.read(buf, 0, buf.size) ?: break
                    if (n > 0) out.write(buf, 0, n)
                }
            } catch (_: IOException) { // recognizer closed its end: a new session takes over
            } finally { try { out.close() } catch (_: IOException) {} }
        }.also { it.start() }

        val r = recognizer ?: (if (!useDefault && SpeechRecognizer.isOnDeviceRecognitionAvailable(this))
            SpeechRecognizer.createOnDeviceSpeechRecognizer(this) else SpeechRecognizer.createSpeechRecognizer(this)).also {
            recognizer = it
            it.setRecognitionListener(listener)
        }
        r.startListening(intentFor(pp[0]))
    }

    private fun intentFor(src: ParcelFileDescriptor?): Intent {
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, !useDefault) // the default one may use Google online (free) when no pack
        if (src != null) i.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, src)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, RATE)
            .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
        return i
    }

    private val listener = object : RecognitionListener {
        override fun onReadyForSpeech(p: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(v: Float) {}
        override fun onBufferReceived(b: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(t: Int, p: Bundle?) {}
        override fun onPartialResults(b: Bundle?) { first(b)?.let { send("partial", it) } }
        override fun onSegmentResults(b: Bundle) { first(b)?.let { send("final", it) } }
        override fun onResults(b: Bundle?) { first(b)?.let { send("final", it) }; restart() }
        override fun onEndOfSegmentedSession() { restart() }
        override fun onError(e: Int) {
            // no speech / timeout are normal on TV (music, ads): just listen again
            val lang = e == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED || e == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE
            if (lang && !useDefault) {
                // ask the system to fetch the free offline pt-PT pack for next time, meanwhile try the default recognizer
                try { recognizer?.triggerModelDownload(intentFor(null)) } catch (_: Exception) {}
                useDefault = true
                recognizer?.destroy()
                recognizer = null
                return restart()
            }
            if (e != SpeechRecognizer.ERROR_NO_MATCH && e != SpeechRecognizer.ERROR_SPEECH_TIMEOUT) send("error", if (lang) "language" else e.toString())
            if (lang || e == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS) stopSelf() else restart()
        }
    }

    private fun restart() { main.postDelayed({ listen() }, 200) }

    private fun first(b: Bundle?) = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.takeIf { it.isNotBlank() }

    private fun send(k: String, v: String) = main.post { sink?.success(mapOf(k to v)) }

    private fun closePipe() {
        pipe?.forEach { try { it.close() } catch (_: IOException) {} }
        pipe = null
    }

    override fun onDestroy() {
        running = false
        main.removeCallbacksAndMessages(null)
        recognizer?.destroy()
        record?.run { try { stop() } catch (_: Exception) {}; release() }
        closePipe()
        projection?.stop()
        main.post { sink?.success(mapOf("stopped" to "")) }
        super.onDestroy()
    }

    companion object {
        const val RATE = 16000
        var sink: EventChannel.EventSink? = null
    }
}
