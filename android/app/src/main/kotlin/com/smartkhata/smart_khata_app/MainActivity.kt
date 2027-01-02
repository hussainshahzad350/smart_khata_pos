package com.smartkhata.smart_khata_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.Activity
import android.content.Intent
import android.content.ClipData
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID

class MainActivity : FlutterActivity() {
    private var receiptSharing: ReceiptSharing? = null
    private var reportSharing: ReportSharing? = null
    private var contactPicker: ContactPicker? = null
    private var pending: MethodChannel.Result? = null
    private var exportFile: File? = null
    private val exportRequest = 7101
    private val importRequest = 7102
    private val maxBytes = 100L * 1024L * 1024L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        receiptSharing = ReceiptSharing(this, flutterEngine.dartExecutor.binaryMessenger)
        reportSharing = ReportSharing(this, flutterEngine.dartExecutor.binaryMessenger)
        contactPicker = ContactPicker(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_khata/backup_documents")
            .setMethodCallHandler { call, result ->
                if (pending != null) {
                    result.error("BUSY", "A file operation is already running.", null)
                } else try {
                    when (call.method) {
                        "applicationId" -> result.success(packageName)
                        "verificationEvidence" -> {
                            require(packageName == "com.smartkhata.smart_khata_app.verification")
                            val evidence = requireNotNull(call.argument<String>("json"))
                            require(evidence.length <= 100000)
                            val file = File(requireNotNull(getExternalFilesDir(null)), "acceptance-result.json")
                            file.writeText(evidence)
                            result.success(true)
                        }
                        "export" -> {
                            val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                            val privateRoot = File(applicationInfo.dataDir).canonicalPath + File.separator
                            require(file.path.startsWith(privateRoot) && file.isFile && file.length() <= maxBytes)
                            pending = result
                            exportFile = file
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/zip"
                                putExtra(Intent.EXTRA_TITLE, "smart-khata-${System.currentTimeMillis()}.zip")
                            }
                            startActivityForResult(intent, exportRequest)
                        }
                        "share" -> {
                            val source = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                            val privateRoot = File(applicationInfo.dataDir).canonicalPath + File.separator
                            require(source.path.startsWith(privateRoot) && source.isFile && source.length() <= maxBytes)
                            val directory = File(cacheDir, "backup-share").apply { mkdirs() }
                            val shared = File(directory, "smart-khata-${UUID.randomUUID()}.zip")
                            source.copyTo(shared)
                            val uri = FileProvider.getUriForFile(this, "$packageName.backup_files", shared)
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "application/zip"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                clipData = ClipData.newRawUri("Smart Khata backup", uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(intent, "Share backup"))
                            result.success(true)
                        }
                        "import" -> {
                            pending = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                            }
                            startActivityForResult(intent, importRequest)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    pending = null
                    exportFile = null
                    result.error("FILE_ACCESS", "Could not open the system file picker.", null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (receiptSharing?.onActivityResult(requestCode) == true) return
        if (reportSharing?.onActivityResult(requestCode, resultCode, data) == true) return
        if (contactPicker?.onActivityResult(requestCode, resultCode, data) == true) return
        if (requestCode != exportRequest && requestCode != importRequest) return
        val result = pending ?: return
        val source = exportFile
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            exportFile = null
            result.success(null)
            return
        }
        Thread {
            var staged: File? = null
            try {
                val value: Any = if (requestCode == exportRequest) {
                    requireNotNull(source)
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { output ->
                        source.inputStream().use { input -> input.copyTo(output) }
                        output.flush()
                    }
                    true
                } else {
                    val file = File(cacheDir, "backup-import-${UUID.randomUUID()}.zip")
                    staged = file
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        file.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            var total = 0L
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                total += count
                                require(total <= maxBytes) { "Backup exceeds 100 MB." }
                                output.write(buffer, 0, count)
                            }
                            output.flush()
                            output.fd.sync()
                        }
                    }
                    file.absolutePath
                }
                runOnUiThread { pending = null; exportFile = null; result.success(value) }
            } catch (_: Exception) {
                staged?.delete()
                runOnUiThread {
                    pending = null
                    exportFile = null
                    result.error("FILE_ACCESS", "File operation failed. Check storage space and the 100 MB limit.", null)
                }
            }
        }.start()
    }
}
