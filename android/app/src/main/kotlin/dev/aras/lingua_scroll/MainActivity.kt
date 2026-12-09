package dev.aras.lingua_scroll

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.OpenableColumns
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Hosts the "ls/asr" channels (phone-side live transcript of the app's own audio, see LiveAsrService) and
 *  "ls/sync" (saved-word sync: a file in any cloud drive via the system picker, and AnkiDroid's content provider). */
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var language = "pt-PT"
    private var pendingLink: MethodChannel.Result? = null
    private var pendingAnki: MethodChannel.Result? = null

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
        MethodChannel(engine.dartExecutor.binaryMessenger, "ls/notify").setMethodCallHandler { call, result ->
            when (call.method) {
                "permission" -> {
                    if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFY)
                    }
                    result.success(null)
                }
                "progress", "done" -> {
                    notifyFeed(call.argument<String>("title") ?: "", call.argument<String>("text") ?: "", call.method == "done", call.argument<Int>("percent") ?: 0)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "ls/sync").setMethodCallHandler { call, result ->
            when (call.method) {
                "link" -> {
                    val create = call.argument<Boolean>("create") == true
                    pendingLink = result
                    // the picker lists every installed document provider: Google Drive, OneDrive, Dropbox, Nextcloud...
                    val i = Intent(if (create) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(if (create) "application/json" else "*/*")
                    if (create) i.putExtra(Intent.EXTRA_TITLE, "linguascroll-words.json")
                    startActivityForResult(i, REQ_LINK)
                }
                "unlink" -> io(result) {
                    contentResolver.releasePersistableUriPermission(Uri.parse(call.argument<String>("uri")),
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    null
                }
                "read" -> io(result) {
                    contentResolver.openInputStream(Uri.parse(call.argument<String>("uri")))?.use {
                        // the file comes from a cloud drive: refuse anything far bigger than a word list could be
                        val out = java.io.ByteArrayOutputStream()
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = it.read(buf)
                            if (n < 0) break
                            out.write(buf, 0, n)
                            if (out.size() > MAX_SYNC_BYTES) throw IllegalStateException("sync file is over 20 MB")
                        }
                        out.toString("UTF-8")
                    }
                }
                "write" -> io(result) {
                    val u = Uri.parse(call.argument<String>("uri"))
                    // "wt" truncates; a few providers only know "w"
                    val out = try { contentResolver.openOutputStream(u, "wt") } catch (e: Exception) { null }
                        ?: contentResolver.openOutputStream(u, "w") ?: throw IllegalStateException("can't write the file")
                    out.use { it.write(call.argument<String>("text")!!.toByteArray(Charsets.UTF_8)) }
                    null
                }
                "ankiState" -> result.success(when {
                    packageManager.resolveContentProvider(ANKI, 0) == null -> "missing"
                    checkSelfPermission(ANKI_PERM) != PackageManager.PERMISSION_GRANTED -> "permission"
                    else -> "ok"
                })
                "ankiPermission" -> {
                    pendingAnki = result
                    requestPermissions(arrayOf(ANKI_PERM), REQ_ANKI)
                }
                "ankiAdd" -> io(result) { ankiAdd(call.argument<List<List<String>>>("notes")!!) }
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
        if (requestCode == REQ_LINK) {
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) pendingLink?.success(null) else {
                contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                }
                pendingLink?.success(mapOf("uri" to uri.toString(), "name" to (name ?: "linguascroll-words.json")))
            }
            pendingLink = null
            return
        }
        if (requestCode != REQ) return
        val ok = resultCode == Activity.RESULT_OK && data != null
        if (ok) {
            startForegroundService(Intent(this, LiveAsrService::class.java)
                .putExtra("code", resultCode).putExtra("data", data).putExtra("language", language))
        }
        pending?.success(ok)
        pending = null
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_ANKI) return
        pendingAnki?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        pendingAnki = null
    }

    /** The background interest search: one notification, a progress bar while it runs, tap opens the app. */
    private fun notifyFeed(title: String, text: String, done: Boolean, percent: Int) {
        val nm = getSystemService(android.app.NotificationManager::class.java)
        nm.createNotificationChannel(android.app.NotificationChannel("feed", "Finding videos", android.app.NotificationManager.IMPORTANCE_LOW))
        val open = android.app.PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            android.app.PendingIntent.FLAG_IMMUTABLE)
        val b = android.app.Notification.Builder(this, "feed")
            .setSmallIcon(if (done) android.R.drawable.stat_sys_download_done else android.R.drawable.stat_sys_download)
            .setContentTitle(title).setContentText(text).setContentIntent(open).setOnlyAlertOnce(true)
        if (done) b.setAutoCancel(true) else b.setOngoing(true).setProgress(100, percent, false)
        nm.notify(NOTIFY_FEED, b.build())
    }

    /** File/provider work off the UI thread; the reply goes back on it. */
    private fun io(result: MethodChannel.Result, work: () -> Any?) = Thread {
        val r = runCatching(work)
        runOnUiThread { r.fold({ result.success(it) }, { result.error("io", it.message ?: it.javaClass.simpleName, null) }) }
    }.start()

    /** AnkiDroid's FlashCardsContract: notes of our own model in our own deck; words already there are skipped. */
    private fun ankiAdd(notes: List<List<String>>): Int {
        val cr = contentResolver
        val base = Uri.parse("content://$ANKI")
        fun find(path: String, cols: Array<String>, name: String): Long? = cr.query(Uri.withAppendedPath(base, path), cols, null, null, null)?.use {
            while (it.moveToNext()) if (it.getString(1) == name) return@use it.getLong(0)
            null
        }
        val deck = find("decks", arrayOf("deck_id", "deck_name"), DECK)
            ?: cr.insert(Uri.withAppendedPath(base, "decks"), ContentValues().apply { put("deck_name", DECK) })!!.lastPathSegment!!.toLong()
        val model = find("models", arrayOf("_id", "name"), MODEL) ?: run {
            val uri = cr.insert(Uri.withAppendedPath(base, "models"), ContentValues().apply {
                put("name", MODEL)
                put("field_names", listOf("Word", "Sentence", "Meaning", "IPA", "Note").joinToString("\u001f"))
                put("num_cards", 1)
                put("css", ".card{font-family:sans-serif;font-size:20px;text-align:center}.w{font-size:34px;font-weight:bold}.s{font-style:italic;opacity:.7;margin-top:12px}.i{opacity:.7}")
                put("deck_id", deck)
                put("sort_field_index", 0)
                put("type", 0)
            })!!
            cr.update(Uri.withAppendedPath(uri, "templates/0"), ContentValues().apply {
                put("card_template_name", "Word → meaning")
                put("question_format", "<div class=w>{{Word}}</div><div class=s>{{Sentence}}</div>")
                put("answer_format", "{{FrontSide}}<hr id=answer><div>{{Meaning}}</div><div class=i>{{IPA}}</div><div>{{Note}}</div>")
            }, null, null)
            uri.lastPathSegment!!.toLong()
        }
        val have = HashSet<String>()
        cr.query(Uri.withAppendedPath(base, "notes"), arrayOf("_id", "flds"), "mid:$model", null, null)?.use {
            while (it.moveToNext()) have += it.getString(1).substringBefore('\u001f')
        }
        var added = 0
        for (f in notes) {
            if (f.isEmpty() || !have.add(f[0])) continue
            val note = cr.insert(Uri.withAppendedPath(base, "notes"), ContentValues().apply {
                put("mid", model)
                put("flds", f.joinToString("\u001f"))
                put("tags", "lingua_scroll pt-PT")
            }) ?: continue
            val cards = Uri.withAppendedPath(note, "cards")
            cr.query(cards, arrayOf("ord"), null, null, null)?.use {
                while (it.moveToNext()) cr.update(Uri.withAppendedPath(cards, it.getString(0)), ContentValues().apply { put("deck_id", deck) }, null, null)
            }
            added++
        }
        return added
    }

    companion object {
        const val REQ = 4711
        const val REQ_LINK = 4712
        const val REQ_ANKI = 4713
        const val REQ_NOTIFY = 4714
        const val NOTIFY_FEED = 4715
        const val MAX_SYNC_BYTES = 20 * 1024 * 1024
        const val ANKI = "com.ichi2.anki.flashcards"
        const val ANKI_PERM = "com.ichi2.anki.permission.READ_WRITE_DATABASE"
        const val DECK = "LinguaScroll Português"
        const val MODEL = "LinguaScroll pt-PT"
    }
}
