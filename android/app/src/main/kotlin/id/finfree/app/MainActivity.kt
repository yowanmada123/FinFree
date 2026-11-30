package id.finfree.app

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finfree/backup")
            .setMethodCallHandler { call, result ->
                if (call.method != "writeDownload") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")!!
                val bytes = call.argument<ByteArray>("bytes")!!
                Thread {
                    try {
                        val where = writeDownload(name, bytes)
                        runOnUiThread { result.success(where) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("WRITE_FAILED", e.message, null) }
                    }
                }.start()
            }
    }

    /**
     * Tulis file ke folder Download/FinFree di HP (offline, tanpa izin
     * tambahan). File lama dengan nama sama milik aplikasi ini DITIMPA.
     * Mengembalikan lokasi yang bisa ditampilkan ke pengguna.
     */
    private fun writeDownload(name: String, bytes: ByteArray): String {
        val folder = "FinFree"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
            val relPath = Environment.DIRECTORY_DOWNLOADS + "/" + folder + "/"
            // cari file lama (hanya file buatan aplikasi ini yang terlihat)
            val existing = resolver.query(
                collection,
                arrayOf(MediaStore.Downloads._ID),
                "${MediaStore.Downloads.DISPLAY_NAME}=? AND ${MediaStore.Downloads.RELATIVE_PATH}=?",
                arrayOf(name, relPath),
                null,
            )?.use { c ->
                if (c.moveToFirst()) {
                    android.content.ContentUris.withAppendedId(collection, c.getLong(0))
                } else null
            }
            val uri = existing ?: resolver.insert(collection, ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, "application/json")
                put(MediaStore.Downloads.RELATIVE_PATH, relPath)
            }) ?: throw IllegalStateException("Tidak bisa membuat file di Download")
            resolver.openOutputStream(uri, "wt")!!.use { it.write(bytes) }
            return "Download/$folder/$name"
        }
        // Android 9 ke bawah: folder milik aplikasi (tanpa izin penyimpanan)
        val dir = File(getExternalFilesDir(null), folder)
        dir.mkdirs()
        val f = File(dir, name)
        f.writeBytes(bytes)
        return f.absolutePath
    }
}
