package com.example.yuanying

import android.Manifest
import android.app.Activity
import android.app.DownloadManager
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Hands browser downloads to Android DownloadManager so progress and completed
 * notifications use the system UI.
 */
class BrowserDownloadBridge private constructor(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private data class PendingDownload(
        val args: Map<*, *>,
        val result: MethodChannel.Result,
    )

    private var pending: PendingDownload? = null

    private val channel = MethodChannel(
        messenger,
        "com.example.yuanying/download",
    ).apply {
        setMethodCallHandler { call, result ->
            when (call.method) {
                "enqueue" -> enqueue(
                    call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(),
                    result,
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun enqueue(args: Map<*, *>, result: MethodChannel.Result) {
        val url = args["url"]?.toString()?.trim().orEmpty()
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            result.error("bad_args", "下载地址无效", null)
            return
        }
        val needsLegacyWritePermission =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                activity.checkSelfPermission(
                    Manifest.permission.WRITE_EXTERNAL_STORAGE,
                ) != PackageManager.PERMISSION_GRANTED

        if (needsLegacyWritePermission) {
            if (pending != null) {
                result.error("busy", "正在等待存储权限", null)
                return
            }
            pending = PendingDownload(args, result)
            activity.requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                REQUEST_STORAGE,
            )
            return
        }
        enqueueNow(args, result)
    }

    private fun enqueueNow(args: Map<*, *>, result: MethodChannel.Result) {
        val url = args["url"]?.toString()?.trim().orEmpty()
        val fileName = sanitize(args["fileName"]?.toString().orEmpty())
        val title = args["title"]?.toString()?.takeIf { it.isNotBlank() }
            ?: fileName
        val mime = args["mimeType"]?.toString()?.takeIf { it.isNotBlank() }
        val userAgent = args["userAgent"]?.toString()?.takeIf { it.isNotBlank() }
        try {
            val request = DownloadManager.Request(Uri.parse(url)).apply {
                setTitle(title)
                setDescription("源影浏览器下载")
                setNotificationVisibility(
                    DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
                )
                setDestinationInExternalPublicDir(
                    "${Environment.DIRECTORY_DOWNLOADS}/源影",
                    fileName,
                )
                setAllowedOverMetered(true)
                setAllowedOverRoaming(true)
                if (mime != null) setMimeType(mime)
                if (userAgent != null) addRequestHeader("User-Agent", userAgent)
            }
            val manager = activity.getSystemService(
                android.content.Context.DOWNLOAD_SERVICE,
            ) as DownloadManager
            manager.enqueue(request)
            result.success("已加入下载：$fileName")
        } catch (error: Exception) {
            result.error(
                "enqueue_failed",
                error.message ?: "下载入队失败",
                null,
            )
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_STORAGE) return false
        val request = pending ?: return true
        pending = null
        if (grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            enqueueNow(request.args, request.result)
        } else {
            request.result.error(
                "permission",
                "未授予存储权限，无法保存到下载目录",
                null,
            )
        }
        return true
    }

    private fun sanitize(raw: String): String {
        val cleaned = raw
            .replace(Regex("[\\\\/:*?\"<>|\\x00-\\x1F]"), "_")
            .replace(Regex("\\s+"), " ")
            .trim()
        if (cleaned.isEmpty() || Regex("^\\.+$").matches(cleaned)) {
            return "download"
        }
        return cleaned.take(120)
    }

    companion object {
        private const val REQUEST_STORAGE = 4202

        fun register(
            activity: Activity,
            messenger: BinaryMessenger,
        ): BrowserDownloadBridge {
            return BrowserDownloadBridge(activity, messenger)
        }
    }
}
