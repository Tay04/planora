package com.example.planora

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "planora/media_picker"
        private const val REQ_PICK_IMAGE = 4041
        private const val REQ_CAPTURE_IMAGE = 4042
        private const val REQ_CAMERA_PERMISSION = 4043
        private const val MAX_IMAGE_BYTES = 8 * 1024 * 1024
    }

    private var pendingImageResult: MethodChannel.Result? = null
    private var pendingCaptureFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickImage" -> {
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
                    }

                    "captureImage" -> {
                        if (pendingImageResult != null) {
                            result.error("BUSY", "Another camera request is already active.", null)
                            return@setMethodCallHandler
                        }
                        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
                            result.error("CAMERA_UNAVAILABLE", "Camera is not available on this device.", null)
                            return@setMethodCallHandler
                        }
                        pendingImageResult = result
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
                            != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.CAMERA),
                                REQ_CAMERA_PERMISSION
                            )
                        } else {
                            launchCameraCapture()
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun launchCameraCapture() {
        val callback = pendingImageResult ?: return
        try {
            val cacheSubdir = File(cacheDir, "camera").apply { mkdirs() }
            val photoFile = File(cacheSubdir, "capture_${System.currentTimeMillis()}.jpg")
            pendingCaptureFile = photoFile
            val photoUri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                photoFile
            )
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, photoUri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (intent.resolveActivity(packageManager) == null) {
                pendingImageResult = null
                pendingCaptureFile = null
                callback.error("CAMERA_UNAVAILABLE", "No camera app is available on this device.", null)
                return
            }
            startActivityForResult(intent, REQ_CAPTURE_IMAGE)
        } catch (e: Exception) {
            pendingImageResult = null
            pendingCaptureFile = null
            callback.error("CAMERA_FAILED", e.message ?: "Unable to open camera.", null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == REQ_CAMERA_PERMISSION) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                launchCameraCapture()
            } else {
                val callback = pendingImageResult
                pendingImageResult = null
                callback?.error(
                    "CAMERA_PERMISSION_DENIED",
                    "Camera permission was denied. Please enable camera access in Settings or upload a photo.",
                    null
                )
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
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
                        callback.error("FILE_TOO_LARGE", "Please select an image smaller than 8 MB.", null)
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

        if (requestCode == REQ_CAPTURE_IMAGE) {
            val callback = pendingImageResult
            val photoFile = pendingCaptureFile
            pendingImageResult = null
            pendingCaptureFile = null
            if (callback == null) return

            if (resultCode != Activity.RESULT_OK) {
                photoFile?.delete()
                callback.success(null)
                return
            }

            try {
                var bytes: ByteArray? = null
                if (photoFile != null && photoFile.exists() && photoFile.length() > 0L) {
                    bytes = photoFile.readBytes()
                    photoFile.delete()
                } else {
                    @Suppress("DEPRECATION")
                    val bmp = data?.extras?.get("data") as? Bitmap
                    if (bmp != null) {
                        val out = ByteArrayOutputStream()
                        bmp.compress(Bitmap.CompressFormat.JPEG, 90, out)
                        bytes = out.toByteArray()
                    }
                }
                if (bytes == null || bytes.isEmpty()) {
                    callback.success(null)
                    return
                }
                if (bytes.size > MAX_IMAGE_BYTES) {
                    callback.error("FILE_TOO_LARGE", "Captured photo exceeds 8 MB. Please try again.", null)
                    return
                }
                callback.success(
                    mapOf(
                        "bytes" to bytes,
                        "mimeType" to "image/jpeg",
                        "fileName" to "camera_${System.currentTimeMillis()}.jpg"
                    )
                )
            } catch (e: Exception) {
                photoFile?.delete()
                callback.error("READ_FAILED", e.message ?: "Failed to read captured photo.", null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
