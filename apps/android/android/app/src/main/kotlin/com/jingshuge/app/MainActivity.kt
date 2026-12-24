package com.jingshuge.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private lateinit var incoming: IncomingBooks
    private val channelName = "com.jingshuge/epub"
    private val createDocumentRequest = 7401
    private var pendingExport: MethodChannel.Result? = null
    private var exportSource: File? = null
    private var suggestedName: String = "净书阁导出.epub"
    private var exportMimeType: String = "application/epub+zip"

    override fun onCreate(savedInstanceState: Bundle?) {
        val launch = intent
        if (IncomingBooks.handles(launch)) setIntent(Intent(Intent.ACTION_MAIN))
        super.onCreate(savedInstanceState)
        if (::incoming.isInitialized) incoming.cleanStaleFiles()
        if (savedInstanceState == null && ::incoming.isInitialized) incoming.receive(launch)
        // 允许内容延伸到挖孔所在的短边，横屏时不会在相机一侧留出黑色边条；
        // 界面仍按系统安全边距避让相机。
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        if (IncomingBooks.handles(intent)) {
            super.onNewIntent(Intent(Intent.ACTION_MAIN))
            if (::incoming.isInitialized) incoming.receive(intent)
        } else {
            super.onNewIntent(intent)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (::incoming.isInitialized) incoming.close()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        incoming = IncomingBooks(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "openUrl") {
                    openExternalUrl(call.argument<String>("url"), result)
                    return@setMethodCallHandler
                }
                if (call.method != "saveAndOpenBook") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pendingExport != null) {
                    result.error("export_in_progress", "已有文件保存窗口打开。", null)
                    return@setMethodCallHandler
                }
                val sourcePath = call.argument<String>("sourcePath")
                val source = sourcePath?.let(::File)
                if (source == null || !source.isFile) {
                    result.error("missing_export", "找不到已生成的文件。", null)
                    return@setMethodCallHandler
                }
                exportSource = source
                suggestedName = call.argument<String>("suggestedName") ?: "净书阁导出.epub"
                exportMimeType = call.argument<String>("mimeType") ?: "application/epub+zip"
                pendingExport = result
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = exportMimeType
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                try {
                    startActivityForResult(intent, createDocumentRequest)
                } catch (error: Exception) {
                    pendingExport = null
                    exportSource = null
                    result.error("save_picker_unavailable", "无法打开系统文件保存窗口。", null)
                }
            }
    }

    /// 只允许打开 http / https 链接（发布页、许可、仓库与隐私说明）。
    private fun openExternalUrl(url: String?, result: MethodChannel.Result) {
        val trimmed = url?.trim().orEmpty()
        if (!trimmed.startsWith("https://") && !trimmed.startsWith("http://")) {
            result.success(false)
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(trimmed)))
            result.success(true)
        } catch (error: Exception) {
            result.success(false)
        }
    }

    @Deprecated("The document picker returns its URI through this activity result.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != createDocumentRequest) return
        val result = pendingExport ?: return
        pendingExport = null
        val source = exportSource
        exportSource = null
        val destination: Uri? = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null || source == null) {
            result.success(false)
            return
        }
        try {
            val output = contentResolver.openOutputStream(destination, "wt")
                ?: throw IllegalStateException("无法写入所选文件。")
            source.inputStream().use { input -> output.use { input.copyTo(it) } }

            val view = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(destination, exportMimeType)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (packageManager.queryIntentActivities(view, android.content.pm.PackageManager.MATCH_DEFAULT_ONLY)
                    .none { it.activityInfo.packageName != packageName }) {
                result.error("no_reader", "文件已保存，但没有可打开它的应用。", null)
                return
            }
            startActivity(Intent.createChooser(view, "选择应用打开").apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(componentName))
            })
            result.success(true)
        } catch (error: Exception) {
            result.error("save_or_open_failed", "保存或打开文件时遇到问题。", null)
        }
    }
}
