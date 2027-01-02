package com.example.yuanying

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * 网盘上传所需的本地目录选择与随机读取桥接。
 *
 * 只处理文档树的读取，不下载、不落盘账号信息。上传目标与解析仍由 Dart 层
 * Wenxi UploadManager 完成。
 */
class NetCloudUploadBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newFixedThreadPool(3)
    private val readers = ConcurrentHashMap<String, InputStream>()
    private var picker: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun activityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_DIRECTORY) return false
        val result = picker ?: return true
        picker = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        try {
            val flags = (data.flags and
                (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
            activity.contentResolver.takePersistableUriPermission(uri, flags)
            result.success(uri.toString())
        } catch (_: Exception) {
            result.error("permission", "无法保存此目录的访问权限", null)
        }
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        activity.stopService(Intent(activity, NetCloudTransferService::class.java))
        readers.values.forEach { runCatching { it.close() } }
        readers.clear()
        io.shutdownNow()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "foreground") {
            try {
                NetCloudTransferService.update(
                    activity,
                    call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(),
                )
                result.success(null)
            } catch (_: Exception) {
                result.error("foreground", "无法更新网盘后台传输服务，请返回应用后重试", null)
            }
            return
        }
        if (call.method == "chooseUploadDirectory") {
            if (picker != null) {
                result.error("busy", "请先关闭当前目录选择窗口", null)
                return
            }
            picker = result
            try {
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                    )
                }
                activity.startActivityForResult(intent, PICK_DIRECTORY)
            } catch (_: Exception) {
                picker = null
                result.error("picker", "无法打开目录选择器", null)
            }
            return
        }
        if (!call.method.startsWith("upload")) {
            result.notImplemented()
            return
        }
        io.execute {
            try {
                val value: Any? = when (call.method) {
                    "uploadScan" -> scanUploadDirectory(call.argument<String>("path").orEmpty())
                    "uploadCheckDirectory" -> {
                        checkDirectory(call.argument<String>("path").orEmpty())
                        null
                    }
                    "uploadStat" -> stat(call.argument<String>("path").orEmpty())
                    "uploadOpenRead" -> open(
                        call.argument<String>("path").orEmpty(),
                        call.argument<Number>("offset")?.toLong() ?: 0L,
                    )
                    "uploadRead" -> read(
                        call.argument<String>("id").orEmpty(),
                        call.argument<Number>("length")?.toInt() ?: 0,
                    )
                    "uploadCloseRead" -> {
                        close(call.argument<String>("id").orEmpty())
                        null
                    }
                    else -> error("未知上传请求")
                }
                main.post { result.success(value) }
            } catch (error: Throwable) {
                main.post {
                    result.error(
                        "operation",
                        error.message ?: "上传源文件不可访问，请重新选择",
                        null,
                    )
                }
            }
        }
    }

    private fun localFile(location: String): File {
        val uri = Uri.parse(location)
        return if (uri.scheme == "file") File(uri.path.orEmpty()) else File(location)
    }

    private fun stat(location: String): Map<String, Any> {
        val uri = Uri.parse(location)
        if (uri.scheme != "content") {
            val file = localFile(location)
            require(file.isAbsolute && file.isFile) { "所选文件不存在" }
            return mapOf(
                "name" to file.name,
                "size" to file.length(),
                "modifiedAt" to file.lastModified(),
            )
        }
        var name = ""
        var size = -1L
        var modified = 0L
        val columns = arrayOf(
            OpenableColumns.DISPLAY_NAME,
            OpenableColumns.SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val cursor = try {
            activity.contentResolver.query(uri, columns, null, null, null)
        } catch (_: IllegalArgumentException) {
            activity.contentResolver.query(uri, columns.take(2).toTypedArray(), null, null, null)
        }
        cursor?.use {
            if (it.moveToFirst()) {
                val nameIndex = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeIndex = it.getColumnIndex(OpenableColumns.SIZE)
                val modifiedIndex = it.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                if (nameIndex >= 0) name = it.getString(nameIndex).orEmpty()
                if (sizeIndex >= 0 && !it.isNull(sizeIndex)) size = it.getLong(sizeIndex)
                if (modifiedIndex >= 0 && !it.isNull(modifiedIndex)) modified = it.getLong(modifiedIndex)
            }
        }
        if (size < 0) {
            activity.contentResolver.openFileDescriptor(uri, "r")?.use { size = it.statSize }
        }
        require(name.isNotBlank() && size >= 0) {
            "文件提供器未返回有效文件信息，请换一个位置选择"
        }
        return mapOf("name" to name, "size" to size, "modifiedAt" to modified)
    }

    private data class UploadDocument(
        val id: String,
        val name: String,
        val mime: String,
        val size: Long,
        val modified: Long,
    )

    private val uploadColumns = arrayOf(
        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        DocumentsContract.Document.COLUMN_MIME_TYPE,
        DocumentsContract.Document.COLUMN_SIZE,
        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
    )

    private fun uploadDocument(cursor: Cursor): UploadDocument {
        fun text(column: String): String {
            val index = cursor.getColumnIndex(column)
            return if (index >= 0 && !cursor.isNull(index)) cursor.getString(index).orEmpty() else ""
        }
        fun number(column: String, fallback: Long): Long {
            val index = cursor.getColumnIndex(column)
            return if (index >= 0 && !cursor.isNull(index)) cursor.getLong(index) else fallback
        }
        val id = text(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
        val name = text(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        val mime = text(DocumentsContract.Document.COLUMN_MIME_TYPE)
        require(
            id.isNotEmpty() &&
                name.isNotBlank() &&
                mime.isNotEmpty() &&
                name != "." &&
                name != ".." &&
                !name.contains('/') &&
                !name.contains('\\'),
        ) { "文件提供器未返回有效的目录内容，请重新选择" }
        return UploadDocument(
            id,
            name,
            mime,
            number(DocumentsContract.Document.COLUMN_SIZE, -1),
            number(DocumentsContract.Document.COLUMN_LAST_MODIFIED, 0),
        )
    }

    private fun checkDirectory(location: String) {
        val uri = Uri.parse(location)
        if (uri.scheme != "content") {
            require(localFile(location).isDirectory) { "所选文件夹不可读取，请重新选择" }
            return
        }
        require(DocumentsContract.isTreeUri(uri)) { "请选择系统文件选择器中的文件夹" }
        val rootId = DocumentsContract.getTreeDocumentId(uri)
        val rootUri = DocumentsContract.buildDocumentUriUsingTree(uri, rootId)
        requireNotNull(
            activity.contentResolver.query(rootUri, uploadColumns, null, null, null),
        ) { "所选文件夹不可读取，请重新选择" }.use { cursor ->
            require(cursor.moveToFirst()) { "所选文件夹已移走，请重新选择" }
            require(uploadDocument(cursor).mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                "请选择文件夹"
            }
        }
    }

    private fun scanUploadDirectory(location: String): Map<String, Any> {
        val tree = Uri.parse(location)
        if (tree.scheme != "content") return scanLocalDirectory(location)
        require(DocumentsContract.isTreeUri(tree)) { "请选择系统文件选择器中的文件夹" }
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val rootUri = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
        val root = requireNotNull(
            activity.contentResolver.query(rootUri, uploadColumns, null, null, null),
        ) { "所选文件夹不可读取，请重新选择" }.use { cursor ->
            require(cursor.moveToFirst()) { "所选文件夹已移走，请重新选择" }
            uploadDocument(cursor)
        }
        require(root.mime == DocumentsContract.Document.MIME_TYPE_DIR) { "请选择文件夹" }
        val pending = ArrayDeque<Pair<String, String>>()
        pending.add(rootId to "")
        val visited = hashSetOf(rootId)
        val directories = arrayListOf("")
        val files = ArrayList<Map<String, Any>>()
        while (pending.isNotEmpty()) {
            val (parentId, relative) = pending.removeFirst()
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
            requireNotNull(
                activity.contentResolver.query(children, uploadColumns, null, null, null),
            ) { "子目录不可读取，请检查文件夹权限后重新选择" }.use { cursor ->
                require(!cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING, false)) {
                    "文件提供器仍在加载目录，请稍后重新选择"
                }
                while (cursor.moveToNext()) {
                    val info = uploadDocument(cursor)
                    val path = if (relative.isEmpty()) info.name else "$relative/${info.name}"
                    require(path.count { it == '/' } < 64) { "文件夹层级过深" }
                    if (info.mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        require(visited.add(info.id)) {
                            "文件提供器返回了重复目录，请换一个位置选择"
                        }
                        directories.add(path)
                        pending.add(info.id to path)
                    } else {
                        val fileUri = DocumentsContract.buildDocumentUriUsingTree(tree, info.id)
                        val size = if (info.size >= 0) info.size else {
                            activity.contentResolver.openFileDescriptor(fileUri, "r")
                                ?.use { it.statSize } ?: -1
                        }
                        require(size >= 0) {
                            "文件提供器未返回有效文件大小，请换一个位置选择"
                        }
                        files.add(
                            mapOf(
                                "location" to fileUri.toString(),
                                "relative" to path,
                                "size" to size,
                                "modifiedAt" to info.modified,
                            ),
                        )
                    }
                    require(files.size + directories.size <= MAX_ENTRIES) {
                        "一次最多上传 10000 个文件和目录，请分批选择"
                    }
                }
            }
        }
        return mapOf(
            "name" to root.name,
            "files" to files,
            "directories" to directories,
        )
    }

    private fun scanLocalDirectory(location: String): Map<String, Any> {
        val root = localFile(location).canonicalFile
        require(root.isDirectory && root.canRead()) { "所选文件夹不可读取" }
        val files = ArrayList<Map<String, Any>>()
        val directories = arrayListOf("")
        var skippedLinks = 0
        val pending = ArrayDeque<Pair<File, String>>()
        pending.add(root to "")
        while (pending.isNotEmpty()) {
            val (directory, relative) = pending.removeFirst()
            require(relative.count { it == '/' } < 64) { "文件夹层级过深" }
            val children = requireNotNull(directory.listFiles()) {
                "子目录不可读取，请检查文件夹权限后重新选择"
            }
            for (child in children) {
                val name = requireNotNull(child.name) { "无法读取文件名称" }
                require(name.isNotBlank() && !name.contains('/') && !name.contains('\\')) {
                    "文件名称无效"
                }
                val path = if (relative.isEmpty()) name else "$relative/$name"
                if (child.canonicalFile != child.absoluteFile) {
                    skippedLinks++
                    continue
                }
                if (child.isDirectory) {
                    directories.add(path)
                    pending.add(child to path)
                } else if (child.isFile) {
                    files.add(
                        mapOf(
                            "location" to child.path,
                            "relative" to path,
                            "size" to child.length(),
                            "modifiedAt" to child.lastModified(),
                        ),
                    )
                }
                require(files.size + directories.size <= MAX_ENTRIES) {
                    "一次最多上传 10000 个文件和目录，请分批选择"
                }
            }
        }
        return mapOf(
            "name" to root.name,
            "location" to root.path,
            "files" to files,
            "directories" to directories,
            "skippedLinks" to skippedLinks,
        )
    }

    private fun open(location: String, offset: Long): String {
        require(offset >= 0 && readers.size < 64) { "文件读取请求过多，请稍后重试" }
        val uri = Uri.parse(location)
        val stream = if (uri.scheme == "content") {
            activity.contentResolver.openInputStream(uri)
        } else {
            FileInputStream(localFile(location))
        }
        requireNotNull(stream) { "所选文件不可读取" }
        try {
            if (offset > 0) {
                var positioned = false
                if (stream is FileInputStream) {
                    try {
                        stream.channel.position(stream.channel.position() + offset)
                        positioned = true
                    } catch (_: Exception) {
                        // 非常规文件流改为顺序丢弃。
                    }
                }
                if (!positioned) {
                    var left = offset
                    val discard = ByteArray(256 * 1024)
                    while (left > 0) {
                        val count = stream.read(
                            discard,
                            0,
                            minOf(left, discard.size.toLong()).toInt(),
                        )
                        check(count > 0) { "文件长度发生变化" }
                        left -= count
                    }
                }
            }
            val id = UUID.randomUUID().toString()
            readers[id] = stream
            return id
        } catch (error: Throwable) {
            stream.close()
            throw error
        }
    }

    private fun read(id: String, length: Int): ByteArray {
        require(length in 1..512 * 1024) { "上传读取长度无效" }
        val stream = requireNotNull(readers[id]) { "文件读取已结束" }
        return synchronized(stream) {
            val bytes = ByteArray(length)
            val count = stream.read(bytes)
            when {
                count <= 0 -> ByteArray(0)
                count == length -> bytes
                else -> bytes.copyOf(count)
            }
        }
    }

    private fun close(id: String) {
        readers.remove(id)?.let { stream ->
            synchronized(stream) { stream.close() }
        }
    }

    companion object {
        private const val CHANNEL = "com.asterlink.app/native"
        private const val PICK_DIRECTORY = 831
        private const val MAX_ENTRIES = 10000
    }
}
