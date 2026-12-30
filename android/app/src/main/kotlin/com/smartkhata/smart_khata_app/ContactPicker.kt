package com.smartkhata.smart_khata_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.ContactsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Single-contact Android system picker using [Intent.ACTION_PICK].
 *
 * Android grants temporary read access solely to the single contact URI chosen
 * by the user, so `READ_CONTACTS` permission is NOT required.
 */
class ContactPicker(private val activity: Activity, messenger: BinaryMessenger) {
    private val requestCodeContact = 7104
    private var pending: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "smart_khata/contact_picker")
            .setMethodCallHandler { call, result ->
                if (call.method != "pickContact") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pending != null) {
                    result.error("BUSY", "Contact picker is already open.", null)
                    return@setMethodCallHandler
                }
                try {
                    val intent = Intent(
                        Intent.ACTION_PICK,
                        ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    )
                    pending = result
                    activity.startActivityForResult(intent, requestCodeContact)
                } catch (_: ActivityNotFoundException) {
                    pending = null
                    result.error("UNAVAILABLE", "No contacts app is available.", null)
                } catch (_: Exception) {
                    pending = null
                    result.error("CONTACT_PICK", "Could not open contacts.", null)
                }
            }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != requestCodeContact) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        try {
            val projection = arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER,
            )
            val cursor = activity.contentResolver.query(uri, projection, null, null, null)
            if (cursor == null) {
                result.error("CONTACT_PICK", "Could not read the selected contact.", null)
                return true
            }
            cursor.use {
                if (!it.moveToFirst()) {
                    result.success(null)
                    return true
                }
                val nameIndex = it.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val numberIndex = it.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                val name = if (nameIndex >= 0) it.getString(nameIndex)?.trim().orEmpty() else ""
                val phone = if (numberIndex >= 0) it.getString(numberIndex)?.trim().orEmpty() else ""
                if (phone.isEmpty()) {
                    result.error("MISSING_PHONE", "Selected contact has no phone number.", null)
                } else {
                    result.success(mapOf("name" to name, "phone" to phone))
                }
            }
        } catch (_: Exception) {
            result.error("CONTACT_PICK", "Could not read the selected contact.", null)
        }
        return true
    }
}
