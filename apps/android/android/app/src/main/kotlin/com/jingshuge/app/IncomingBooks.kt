package com.jingshuge.app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** A single pending grant, delivered once after Flutter restores the editor. */
class IncomingBooks(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        fun handles(intent: Intent) = intent.action == Intent.ACTION_SEND || intent.action == Intent.ACTION_VIEW
        private const val LIMIT = 256L * 1024 * 1024
        private const val STALE_CACHE_MS = 24L * 60 * 60 * 1000

        fun isStaleCacheFile(
            name: String,
            path: String,
            lastModified: Long,
            now: Long,
            activePaths: Set<String>,
            ttlMs: Long = STALE_CACHE_MS,
        ): Boolean = name.startsWith("incoming-") && path !in activePaths && now - lastModified >= ttlMs
    }

    private val channel = MethodChannel(messenger, "jingshuge/incoming_books")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: Map<String, String>? = null
    private val delivered = mutableSetOf<String>()
    private var busy = false
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeBook" -> {
                    pending?.get("path")?.let { delivered.add(it) }
                    result.success(pending)
                    pending = null
                }
                "releaseBook" -> {
                    val path = call.arguments as? String
                    if (path != null && delivered.remove(path)) File(path).delete()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun receive(intent: Intent) {
        if (!handles(intent) || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        if (busy || pending != null) {
            android.widget.Toast.makeText(context, "请先完成上一本书的导入。", android.widget.Toast.LENGTH_SHORT).show()
            return
        }
        busy = true
        worker.execute {
            val data = try {
                copyBook(intent)
            } catch (_: Exception) {
                mapOf("error" to "无法读取分享的文件，请在净书阁中选择原书。")
            }
            main.post {
                busy = false
                if (closed) data["path"]?.let { File(it).delete() }
                else {
                    pending = data
                    channel.invokeMethod("bookAvailable", null)
                }
            }
        }
    }

    /** Remove leftover copies from dead processes without touching active or fresh files. */
    fun cleanStaleFiles(now: Long = System.currentTimeMillis()) {
        val active = pending?.get("path")?.let { setOf(it) }.orEmpty() + delivered
        context.cacheDir.listFiles()?.forEach { file ->
            if (file.isFile && isStaleCacheFile(file.name, file.absolutePath, file.lastModified(), now, active)) {
                file.delete()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun copyBook(intent: Intent): Map<String, String> {
        val invalid = mapOf("error" to "请分享单个 TXT、EPUB 或 DOCX 文件，而不是文字或链接。")
        val clip = intent.clipData
        if (clip != null && clip.itemCount != 1) return invalid
        val uri = if (intent.action == Intent.ACTION_VIEW) intent.data else
            (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: clip?.getItemAt(0)?.uri ?: intent.data)
        if (uri == null) {
            val textOnly = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.isNotBlank() == true ||
                clip?.getItemAt(0)?.text?.isNotBlank() == true ||
                (intent.action == Intent.ACTION_SEND && intent.type == "text/plain")
            return mapOf(
                "error" to if (textOnly) {
                    "收到的是文字或网页链接，当前书稿未改动。请在文件管理器中长按 TXT、EPUB 或 DOCX 文件选择分享。"
                } else {
                    "请分享单个 TXT、EPUB 或 DOCX 文件。"
                },
            )
        }
        val authority = uri.authority ?: return invalid
        if (uri.scheme != "content" || authority.substringAfterLast('@').startsWith(context.packageName) ||
            context.checkUriPermission(uri, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION) != PackageManager.PERMISSION_GRANTED) return invalid
        val resolver = context.contentResolver
        val original = runCatching {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull() ?: uri.lastPathSegment.orEmpty()
        val name = original.substringAfterLast('/').substringAfterLast('\\').filterNot { it.isISOControl() }.takeLast(180)
        val ext = name.substringAfterLast('.', "").lowercase()
        val suffix = when {
            ext in setOf("txt", "epub", "docx") -> ext
            ext.isNotEmpty() -> return invalid
            else -> when (resolver.getType(uri) ?: intent.type) {
                "text/plain" -> "txt"
                "application/epub+zip" -> "epub"
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
                else -> return invalid
            }
        }
        val file = File.createTempFile("incoming-", ".$suffix", context.cacheDir)
        var complete = false
        try {
            val stream = resolver.openInputStream(uri) ?: return invalid
            stream.use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    var total = 0L
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        total += n
                        if (total > LIMIT) return mapOf("error" to "分享文件超过 256 MiB，请改用应用内选书。")
                        if (Thread.currentThread().isInterrupted || n == 0) return invalid
                        output.write(buffer, 0, n)
                    }
                    if (total == 0L) return invalid
                }
            }
            complete = true
            return mapOf("path" to file.path, "name" to if (ext.isEmpty()) "${name.ifBlank { "分享书稿" }}.$suffix" else name)
        } finally {
            if (!complete) file.delete()
        }
    }

    fun close() {
        closed = true
        worker.shutdownNow()
        pending?.get("path")?.let { File(it).delete() }
        channel.setMethodCallHandler(null)
    }
}
