package tech.miyukivigil.seaphone

import android.content.ContentUris
import android.content.Context
import android.database.ContentObserver
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Base64
import android.util.Size
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class SeaHubWatcher(
    private val context: Context,
    private val sendControl: (JSONObject) -> Unit,
) {
    private val exec = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var observer: ContentObserver? = null
    @Volatile private var lastSeenImageId: Long = -1L
    private var debounceTask: Runnable? = null

    fun start() {
        stop()
        try {
            val obs = object : ContentObserver(mainHandler) {
                override fun onChange(selfChange: Boolean, uri: Uri?) {
                    scheduleChangeScan()
                }
            }
            context.contentResolver.registerContentObserver(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                true,
                obs
            )
            observer = obs
        } catch (_: Exception) {}
        pushFullSync()
    }

    fun stop() {
        debounceTask?.let { mainHandler.removeCallbacks(it) }
        debounceTask = null
        observer?.let {
            try { context.contentResolver.unregisterContentObserver(it) } catch (_: Exception) {}
        }
        observer = null
    }

    private fun scheduleChangeScan() {
        debounceTask?.let { mainHandler.removeCallbacks(it) }
        val r = Runnable { exec.execute { checkNewestAndSync() } }
        debounceTask = r
        mainHandler.postDelayed(r, 700L)
    }

    fun pushFullSync() {
        exec.execute {
            val arr = JSONArray()
            val items = queryRecentImages(18) + queryRecentDownloads(6)
            items.sortedByDescending { it.optLong("time_ms") }
                .take(24)
                .forEach { arr.put(it) }
            sendControl(JSONObject().put("type", "hub_sync").put("items", arr))
        }
    }

    private fun checkNewestAndSync() {
        val imgs = queryRecentImages(1)
        if (imgs.isNotEmpty()) {
            val newest = imgs[0]
            val idStr = newest.optString("id")
            val numId = idStr.removePrefix("img-").toLongOrNull() ?: -1L
            if (numId > 0 && numId != lastSeenImageId) {
                lastSeenImageId = numId
                sendControl(JSONObject().put("type", "hub_item").put("item", newest))
                // Auto-sync phone screenshots straight into Linux Wayland image clipboard!
                if (newest.optString("kind") == "screenshot") {
                    val uriStr = newest.optString("uri")
                    if (uriStr.isNotEmpty()) {
                        pushImageClipboard(Uri.parse(uriStr))
                    }
                }
            }
        }
    }

    private fun pushImageClipboard(uri: Uri) {
        try {
            val bytes = context.contentResolver.openInputStream(uri)?.use { ins ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(16 * 1024)
                var total = 0
                while (true) {
                    val n = ins.read(buf)
                    if (n <= 0) break
                    total += n
                    if (total > 6 * 1024 * 1024) return
                    out.write(buf, 0, n)
                }
                out.toByteArray()
            } ?: return
            val mime = context.contentResolver.getType(uri) ?: "image/png"
            val b64 = Base64.encodeToString(bytes, Base64.NO_WRAP)
            sendControl(
                JSONObject()
                    .put("type", "clipboard_image")
                    .put("mime", mime)
                    .put("data_b64", b64)
                    .put("ts", System.currentTimeMillis())
            )
        } catch (_: Exception) {}
    }

    private fun queryRecentImages(limit: Int): List<JSONObject> {
        val out = mutableListOf<JSONObject>()
        try {
            val cols = arrayOf(
                MediaStore.Images.Media._ID,
                MediaStore.Images.Media.DISPLAY_NAME,
                MediaStore.Images.Media.MIME_TYPE,
                MediaStore.Images.Media.SIZE,
                MediaStore.Images.Media.DATE_ADDED,
                MediaStore.Images.Media.RELATIVE_PATH,
            )
            context.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                cols,
                null,
                null,
                "${MediaStore.Images.Media.DATE_ADDED} DESC"
            )?.use { c ->
                val idIdx = c.getColumnIndex(MediaStore.Images.Media._ID)
                val nameIdx = c.getColumnIndex(MediaStore.Images.Media.DISPLAY_NAME)
                val mimeIdx = c.getColumnIndex(MediaStore.Images.Media.MIME_TYPE)
                val sizeIdx = c.getColumnIndex(MediaStore.Images.Media.SIZE)
                val dateIdx = c.getColumnIndex(MediaStore.Images.Media.DATE_ADDED)
                val pathIdx = c.getColumnIndex(MediaStore.Images.Media.RELATIVE_PATH)
                while (c.moveToNext() && out.size < limit) {
                    val id = c.getLong(idIdx)
                    if (lastSeenImageId < 0L) lastSeenImageId = id
                    val name = c.getString(nameIdx) ?: "image_$id.jpg"
                    val mime = c.getString(mimeIdx) ?: "image/jpeg"
                    val size = c.getLong(sizeIdx)
                    val timeMs = c.getLong(dateIdx) * 1000L
                    val rel = if (pathIdx >= 0) c.getString(pathIdx).orEmpty() else ""
                    val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)
                    val isShot = rel.contains("Screenshot", ignoreCase = true) ||
                        name.contains("Screenshot", ignoreCase = true)
                    val obj = JSONObject()
                        .put("id", "img-$id")
                        .put("name", name)
                        .put("kind", if (isShot) "screenshot" else "photo")
                        .put("mime", mime)
                        .put("size", size)
                        .put("uri", uri.toString())
                        .put("time_ms", timeMs)
                    loadThumbB64(uri)?.let { obj.put("thumb_b64", it) }
                    out.add(obj)
                }
            }
        } catch (_: Exception) {}
        return out
    }

    private fun queryRecentDownloads(limit: Int): List<JSONObject> {
        val out = mutableListOf<JSONObject>()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return out
        try {
            val cols = arrayOf(
                MediaStore.Downloads._ID,
                MediaStore.Downloads.DISPLAY_NAME,
                MediaStore.Downloads.MIME_TYPE,
                MediaStore.Downloads.SIZE,
                MediaStore.Downloads.DATE_ADDED,
            )
            context.contentResolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                cols,
                null,
                null,
                "${MediaStore.Downloads.DATE_ADDED} DESC"
            )?.use { c ->
                val idIdx = c.getColumnIndex(MediaStore.Downloads._ID)
                val nameIdx = c.getColumnIndex(MediaStore.Downloads.DISPLAY_NAME)
                val mimeIdx = c.getColumnIndex(MediaStore.Downloads.MIME_TYPE)
                val sizeIdx = c.getColumnIndex(MediaStore.Downloads.SIZE)
                val dateIdx = c.getColumnIndex(MediaStore.Downloads.DATE_ADDED)
                while (c.moveToNext() && out.size < limit) {
                    val id = c.getLong(idIdx)
                    val name = c.getString(nameIdx) ?: "file_$id"
                    val mime = c.getString(mimeIdx) ?: "application/octet-stream"
                    val size = c.getLong(sizeIdx)
                    val timeMs = c.getLong(dateIdx) * 1000L
                    val uri = ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, id)
                    val obj = JSONObject()
                        .put("id", "dl-$id")
                        .put("name", name)
                        .put("kind", if (mime.startsWith("image/")) "photo" else "file")
                        .put("mime", mime)
                        .put("size", size)
                        .put("uri", uri.toString())
                        .put("time_ms", timeMs)
                    if (mime.startsWith("image/")) {
                        loadThumbB64(uri)?.let { obj.put("thumb_b64", it) }
                    }
                    out.add(obj)
                }
            }
        } catch (_: Exception) {}
        return out
    }

    private fun loadThumbB64(uri: Uri): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val bmp = context.contentResolver.loadThumbnail(uri, Size(128, 128), null)
                val baos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, 76, baos)
                bmp.recycle()
                Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
            } else null
        } catch (_: Exception) {
            null
        }
    }
}
