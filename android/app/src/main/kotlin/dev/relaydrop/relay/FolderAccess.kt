package dev.relaydrop.relay

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.documentfile.provider.DocumentFile
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** The Android picker grants a content URI, which is valid for this activity.
 * Never derive a filesystem path from the URI or a document display name. */
class FolderAccess(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null
    private val resolver get() = activity.contentResolver

    fun choose(source: Boolean, result: MethodChannel.Result) {
        if (pending != null) return result.error("busy", "Folder picker already open", null)
        pending = result
        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (!source) picker.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        try {
            activity.startActivityForResult(picker, if (source) 7101 else 7102)
        } catch (e: Exception) {
            pending = null
            throw e
        }
    }

    fun handle(request: Int, status: Int, intent: Intent?): Boolean {
        if (request != 7101 && request != 7102) return false
        val result = pending ?: return false
        pending = null
        val uri = intent?.data
        if (status != Activity.RESULT_OK || uri == null) {
            result.success(null)
        } else if (request == 7102) {
            result.success(uri.toString())
        } else {
            Thread {
                try {
                    val files = snapshot(uri)
                    activity.runOnUiThread { result.success(files) }
                } catch (e: Exception) {
                    activity.runOnUiThread { result.error("folder", e.message, null) }
                }
            }.start()
        }
        return true
    }

    private fun segment(name: String): String {
        require(name.isNotBlank() && name != "." && name != ".." &&
            !name.contains('/') && !name.contains('\\'))
        return name
    }

    private fun snapshot(uri: Uri): List<Map<String, String>> {
        val root = checkNotNull(DocumentFile.fromTreeUri(activity, uri))
        val outputs = mutableListOf<Map<String, String>>()
        val temporary = mutableListOf<File>()
        val seen = mutableSetOf<Uri>()
        fun collect(dir: DocumentFile, prefix: String, depth: Int) {
            require(depth <= 64 && seen.size < 4096 && seen.add(dir.uri))
            require(dir.canRead())
            for (child in dir.listFiles()) {
                val path = prefix + "/" + segment(checkNotNull(child.name))
                if (child.isDirectory) {
                    collect(child, path, depth + 1)
                } else {
                    require(child.isFile && outputs.size < 1000)
                    val copy = File.createTempFile("relay-pick-", ".part", activity.cacheDir)
                    temporary.add(copy)
                    val expected = child.length()
                    val count = checkNotNull(resolver.openInputStream(child.uri)).use { input ->
                        copy.outputStream().use { output -> input.copyTo(output) }
                    }
                    check(expected == 0L || count == expected)
                    outputs.add(mapOf("file" to copy.absolutePath, "path" to path))
                }
            }
        }
        try {
            collect(root, segment(root.name ?: "Folder"), 0)
            return outputs
        } catch (e: Exception) {
            temporary.forEach { it.delete() }
            throw e
        }
    }

    fun write(source: File, target: Uri) {
        val count = checkNotNull(resolver.openOutputStream(target)).use { output ->
            source.inputStream().use { it.copyTo(output) }
        }
        check(count == source.length())
    }

    fun displayName(uri: Uri, fallback: String): String =
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: fallback

    fun export(source: File, path: String, target: String): String {
        var dir = checkNotNull(DocumentFile.fromTreeUri(activity, Uri.parse(target)))
        val parts = path.split('/').map(::segment)
        for (name in parts.dropLast(1)) {
            dir = dir.findFile(name) ?: checkNotNull(dir.createDirectory(name))
            require(dir.isDirectory)
        }
        val name = parts.last()
        var candidate = name
        var n = 0
        while (dir.findFile(candidate) != null) {
            require(++n < 10000)
            candidate = "$n-$name"
        }
        // createFile asks the provider for a new document. Never write to a found URI.
        val output = checkNotNull(dir.createFile("application/octet-stream", candidate))
        try {
            write(source, output.uri)
            return (listOf("Selected folder") + parts.dropLast(1) + (output.name ?: candidate)).joinToString("/")
        } catch (e: Exception) {
            output.delete()
            throw e
        }
    }
}
