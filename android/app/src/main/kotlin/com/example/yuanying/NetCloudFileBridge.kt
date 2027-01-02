package com.example.yuanying

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** 网盘下载文件的系统打开、打开方式和分享桥接。 */
class NetCloudFileBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL)

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            val path = call.argument<String>("path").orEmpty()
            if (call.method == "openDirectory") {
                val directory = File(path).canonicalFile
                require(directory.isDirectory && directory.canRead()) {
                    "下载目录不存在或无权限访问"
                }
                val external = Environment.getExternalStorageDirectory().canonicalFile
                val underExternal =
                    directory.path == external.path ||
                        directory.path.startsWith(external.path + File.separator)
                val uri = if (underExternal) {
                    val relative = directory.path
                        .removePrefix(external.path)
                        .trimStart(File.separatorChar)
                        .replace(File.separatorChar, '/')
                    DocumentsContract.buildDocumentUri(
                        "com.android.externalstorage.documents",
                        if (relative.isEmpty()) "primary:" else "primary:$relative",
                    )
                } else {
                    FileProvider.getUriForFile(
                        activity,
                        "${activity.packageName}.netcloud.files",
                        directory,
                    )
                }
                start(
                    Intent.createChooser(
                        Intent(Intent.ACTION_VIEW).setDataAndType(
                            uri,
                            "vnd.android.document/directory",
                        ),
                        "选择文件管理器",
                    ),
                    uri,
                    "vnd.android.document/directory",
                    result,
                )
                return
            }
            val uri = resolve(path)
            val mime = mimeType(uri, call.argument<String>("name").orEmpty())
            when (call.method) {
                "openFile" -> start(
                    readableIntent(uri, mime, share = false),
                    uri,
                    mime,
                    result,
                )
                "openWith" -> start(
                    Intent.createChooser(
                        readableIntent(uri, mime, share = false),
                        "选择应用打开",
                    ),
                    uri,
                    mime,
                    result,
                )
                "shareFile" -> {
                    val send = readableIntent(uri, mime, share = true)
                    start(Intent.createChooser(send, "分享文件"), uri, mime, result)
                }
                else -> result.notImplemented()
            }
        } catch (error: Throwable) {
            result.error(
                "file_action",
                error.message ?: "文件操作失败，请检查文件访问权限",
                null,
            )
        }
    }

    private fun resolve(path: String): Uri {
        require(path.isNotBlank()) { "文件路径无效" }
        val parsed = Uri.parse(path)
        if (parsed.scheme == "content") return parsed
        val file = if (parsed.scheme == "file") File(parsed.path.orEmpty()) else File(path)
        require(file.isFile && file.canRead()) { "文件已被移动、删除或无权访问" }
        return FileProvider.getUriForFile(
            activity,
            "${activity.packageName}.netcloud.files",
            file,
        )
    }

    private fun mimeType(uri: Uri, name: String): String {
        val extension = name.substringAfterLast('.', "").lowercase().ifEmpty {
            uri.lastPathSegment.orEmpty().substringAfterLast('.', "").lowercase()
        }
        if (extension == "apk") return "application/vnd.android.package-archive"
        val fromName = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
        if (!fromName.isNullOrBlank()) return fromName
        val stored = runCatching { activity.contentResolver.getType(uri) }.getOrNull()
        return stored?.substringBefore(';')?.trim()?.lowercase()
            ?.takeUnless {
                it.isBlank() || it == "application/octet-stream" || it == "*/*"
            }
            ?: "application/octet-stream"
    }

    private fun readableIntent(uri: Uri, mime: String, share: Boolean): Intent =
        (if (share) {
            Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
        } else {
            Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
        }).apply {
            // Chooser 只稳定转发自己的 ClipData/Flag。接收应用在部分 ROM 上
            // 还必须能读到与 MIME 匹配的 ClipData，否则分享会显示“无法访问”。
            clipData = ClipData("源影网盘文件", arrayOf(mime), ClipData.Item(uri))
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }

    private fun start(
        intent: Intent,
        uri: Uri,
        mime: String,
        result: MethodChannel.Result,
    ) {
        intent.clipData = ClipData(
            "源影网盘文件",
            arrayOf(mime),
            ClipData.Item(uri),
        )
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            activity.startActivity(intent)
            result.success(null)
        } catch (_: ActivityNotFoundException) {
            result.error("no_app", "没有可用于打开此文件的应用", null)
        }
    }

    companion object {
        private const val CHANNEL = "com.example.yuanying/net_cloud_files"
    }
}
