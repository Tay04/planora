package com.example.planora

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "planora/media_picker"
        private const val REQ_PICK_IMAGE = 4041
        private const val MAX_IMAGE_BYTES = 5 * 1024 * 1024
    }

    private var pendingImageResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickImage") {
                    if (pendingImageResult != null) {
                        result.error("BUSY", "Another image picker request is already active.", null)
                        return@setMethodCallHandler
                    }
                    pendingImageResult = result
                    val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                    startActivityForResult(
                        Intent.createChooser(intent, "Select Photo"),
                        REQ_PICK_IMAGE
                    )
                } else {
                    result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_IMAGE) {
            val callback = pendingImageResult
            pendingImageResult = null
            if (callback == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            val uri: Uri = data.data!!
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val raw = input.readBytes()
                    if (raw.size > MAX_IMAGE_BYTES) {
                        callback.error("FILE_TOO_LARGE", "Please select an image smaller than 5 MB.", null)
                        return
                    }
                    raw
                }
                if (bytes == null || bytes.isEmpty()) {
                    callback.success(null)
                    return
                }
                val mimeType = contentResolver.getType(uri) ?: "image/jpeg"
                callback.success(
                    mapOf(
                        "bytes" to bytes,
                        "mimeType" to mimeType,
                        "fileName" to (uri.lastPathSegment ?: "photo.jpg")
                    )
                )
            } catch (e: Exception) {
                callback.error("READ_FAILED", e.message ?: "Failed to read selected image.", null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
