package com.smartkhata.smart_khata_app

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Owner-only A4 PDF report sharing and saving through the existing FileProvider.
 *
 * Intentionally separate from ReceiptSharing.kt so customer receipt isolation
 * remains strict.
 */
class ReportSharing(private val activity: Activity, messenger: BinaryMessenger) {
    private val shareRequest = 7105
    private val saveRequest = 7106
    private val maxBytes = 25L * 1024L * 1024L
    private var pending: MethodChannel.Result? = null
    private var stagedFile: File? = null

    init {
        MethodChannel(messenger, "smart_khata/report_pdf").setMethodCallHandler { call, result ->
            if (pending != null) {
                result.error("BUSY", "Report sharing is already running.", null)
            } else try {
                val path = requireNotNull(call.argument<String>("path"))
                val fileName = (call.argument<String>("fileName") ?: "smart-khata-report.pdf")
                    .replace(Regex("[^A-Za-z0-9._-]"), "_")
                val source = File(path).canonicalFile
                val directory = File(activity.cacheDir, "report-pdf").canonicalFile
                require(
                    source.parentFile == directory &&
                        source.isFile &&
                        source.extension.equals("pdf", ignoreCase = true) &&
                        source.length() in 1..maxBytes,
                )
                when (call.method) {
                    "share" -> {
                        val uri = FileProvider.getUriForFile(
                            activity,
                            "${activity.packageName}.backup_files",
                            source,
                        )
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "application/pdf"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newRawUri("Smart Khata report", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        stagedFile = source
                        pending = result
                        activity.startActivityForResult(
                            Intent.createChooser(intent, "Share PDF report"),
                            shareRequest,
                        )
                    }
                    "save" -> {
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/pdf"
                            putExtra(
                                Intent.EXTRA_TITLE,
                                if (fileName.endsWith(".pdf", ignoreCase = true)) fileName else "$fileName.pdf",
                            )
                        }
                        stagedFile = source
                        pending = result
                        activity.startActivityForResult(intent, saveRequest)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                stagedFile?.delete()
                stagedFile = null
                pending = null
                result.error("REPORT_PDF", "Could not share or save PDF report.", null)
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != shareRequest && requestCode != saveRequest) return false
        val result = pending ?: return true
        val source = stagedFile
        if (requestCode == shareRequest) {
            source?.delete()
            stagedFile = null
            pending = null
            result.success(true)
            return true
        }
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || source == null) {
            source?.delete()
            stagedFile = null
            pending = null
            result.success(false)
            return true
        }
        Thread {
            try {
                requireNotNull(activity.contentResolver.openOutputStream(uri, "wt")).use { output ->
                    source.inputStream().use { input -> input.copyTo(output) }
                    output.flush()
                }
                activity.runOnUiThread {
                    source.delete()
                    stagedFile = null
                    pending = null
                    result.success(true)
                }
            } catch (_: Exception) {
                activity.runOnUiThread {
                    source.delete()
                    stagedFile = null
                    pending = null
                    result.error("REPORT_PDF", "Could not save PDF report.", null)
                }
            }
        }.start()
        return true
    }
}
