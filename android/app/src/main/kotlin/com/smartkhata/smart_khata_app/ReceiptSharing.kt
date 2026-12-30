package com.smartkhata.smart_khata_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.ClipData
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Customer receipts share through the same FileProvider as backup export. */
class ReceiptSharing(private val activity: Activity, messenger: BinaryMessenger) {
    private val request = 7103
    private var pending: MethodChannel.Result? = null
    private var image: File? = null
    init {
        MethodChannel(messenger, "smart_khata/receipt_share").setMethodCallHandler { call, result ->
            if (call.method == "openWhatsApp") {
                try {
                    val rawUrl = requireNotNull(call.argument<String>("url"))
                    val uri = Uri.parse(rawUrl)
                    require(uri.scheme == "https" && uri.host == "wa.me") {
                        "Only https://wa.me links are supported."
                    }
                    val intent = Intent(Intent.ACTION_VIEW, uri)
                    activity.startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                } catch (_: Exception) {
                    result.error("WHATSAPP_OPEN", "Could not open WhatsApp.", null)
                }
                return@setMethodCallHandler
            }
            if (pending != null) {
                result.error("BUSY", "Sharing is already running.", null)
            } else try {
                when (call.method) {
                    "text" -> {
                        val text = requireNotNull(call.argument<String>("text"))
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        activity.startActivity(Intent.createChooser(intent, "Share receipt"))
                        result.success(null)
                    }
                    "image" -> {
                        val source = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                        val directory = File(activity.cacheDir, "receipt-share").canonicalFile
                        require(source.parentFile == directory && source.isFile && source.extension == "png")
                        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.backup_files", source)
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/png"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newRawUri("Smart Khata receipt", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        image = source
                        pending = result
                        activity.startActivityForResult(Intent.createChooser(intent, "Share receipt"), request)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                image?.delete()
                image = null
                pending = null
                result.error("RECEIPT_SHARE", "Could not share receipt.", null)
            }
        }
    }
    fun onActivityResult(requestCode: Int): Boolean {
        if (requestCode != request) return false
        image?.delete()
        image = null
        pending?.success(true)
        pending = null
        return true
    }
}
