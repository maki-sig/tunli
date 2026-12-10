package com.example.tunli

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract as Documents
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

internal class ImportFolders(private val activity: Activity, channel: MethodChannel) {
    private val executor = Executors.newSingleThreadExecutor()
    private var pendingPick: MethodChannel.Result? = null
    private var pendingPermission: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> {
                    if (pendingPick != null) {
                        result.error("picker_busy", "A folder picker is already open.", null)
                    } else {
                        pendingPick = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                            )
                            activity.startActivityForResult(intent, REQUEST)
                        } catch (error: Exception) {
                            pendingPick = null
                            result.error("picker_failed", error.message, null)
                        }
                    }
                }
                "audioPermission" -> requestAudioPermission(result)
                "audioVolumes" -> work(result) {
                    if (Build.VERSION.SDK_INT >= 29) {
                        MediaStore.getExternalVolumeNames(activity).sorted()
                    } else {
                        listOf("external")
                    }
                }
                "audioPage" -> work(result) {
                    audioPage(
                        requireNotNull(call.argument<String>("volume")),
                        (call.argument<Number>("after") ?: 0).toLong(),
                    )
                }
                "children" -> work(result) {
                    children(
                        Uri.parse(requireNotNull(call.argument<String>("tree"))),
                        call.argument<String>("directory")
                    )
                }
                "copy" -> work(result) {
                    val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                    val destination = File(requireNotNull(call.argument<String>("destination")))
                    check(destination.canonicalFile.toPath().startsWith(activity.cacheDir.canonicalFile.toPath())) {
                        "The staging file must be inside the app cache."
                    }
                    requireNotNull(activity.contentResolver.openInputStream(uri)).use { input ->
                        destination.outputStream().use { output -> input.copyTo(output) }
                    }
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun work(result: MethodChannel.Result, action: () -> Any?) {
        executor.execute {
            try {
                val value = action()
                activity.runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                activity.runOnUiThread { result.error("folder_access", error.message, null) }
            }
        }
    }

    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pendingPick ?: return true
        pendingPick = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        try {
            if (uri != null) {
                activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            result.success(uri?.toString())
        } catch (error: Exception) {
            result.error("folder_access", error.message, null)
        }
        return true
    }

    private fun children(tree: Uri, directory: String?): List<Map<String, Any?>> {
        val root = directory ?: Documents.getTreeDocumentId(tree)
        val uri = Documents.buildChildDocumentsUriUsingTree(tree, root)
        val columns = arrayOf(
            Documents.Document.COLUMN_DOCUMENT_ID,
            Documents.Document.COLUMN_DISPLAY_NAME,
            Documents.Document.COLUMN_MIME_TYPE,
            Documents.Document.COLUMN_SIZE
        )
        return buildList {
            requireNotNull(activity.contentResolver.query(uri, columns, null, null, null)).use { cursor ->
                while (cursor.moveToNext()) {
                    val id = cursor.getString(0)
                    add(mapOf(
                        "id" to id,
                        "name" to (cursor.getString(1) ?: id),
                        "directory" to (cursor.getString(2) == Documents.Document.MIME_TYPE_DIR),
                        "size" to if (cursor.isNull(3)) null else cursor.getLong(3),
                        "uri" to Documents.buildDocumentUriUsingTree(tree, id).toString()
                    ))
                }
            }
        }
    }

    private fun requestAudioPermission(result: MethodChannel.Result) {
        val permission = if (Build.VERSION.SDK_INT >= 33) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
        if (activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
        } else if (pendingPermission != null) {
            result.error("permission_busy", "Audio permission is already being requested.", null)
        } else {
            pendingPermission = result
            activity.requestPermissions(arrayOf(permission), AUDIO_PERMISSION)
        }
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != AUDIO_PERMISSION) return
        val result = pendingPermission
        pendingPermission = null
        result?.success(grants.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    @Suppress("DEPRECATION")
    private fun audioPage(volume: String, after: Long): List<Map<String, Any?>> {
        val audio = MediaStore.Audio.Media.getContentUri(volume)
        val id = MediaStore.Audio.Media._ID
        val folderColumn = if (Build.VERSION.SDK_INT >= 29) {
            MediaStore.Audio.Media.RELATIVE_PATH
        } else {
            MediaStore.Audio.Media.DATA
        }
        val columns = arrayOf(id, MediaStore.Audio.Media.DISPLAY_NAME, MediaStore.Audio.Media.SIZE, folderColumn)
        return buildList {
            requireNotNull(activity.contentResolver.query(
                audio, columns, "$id > ?", arrayOf(after.toString()), "$id ASC",
            )).use { cursor ->
                while (size < 128 && cursor.moveToNext()) {
                    val audioId = cursor.getLong(0)
                    val location = cursor.getString(3).orEmpty()
                    val directory = if (Build.VERSION.SDK_INT >= 29) {
                        val storage = if (volume == MediaStore.VOLUME_EXTERNAL_PRIMARY) "primary" else volume
                        "$storage:${location.trimEnd('/')}"
                    } else {
                        val primary = Environment.getExternalStorageDirectory().path
                        val parent = File(location).parent.orEmpty()
                        when {
                            parent == primary -> "primary:"
                            parent.startsWith("$primary/") -> "primary:${parent.removePrefix("$primary/")}"
                            parent.startsWith("/storage/") -> {
                                val parts = parent.removePrefix("/storage/").split('/', limit = 2)
                                "${parts.first()}:${parts.getOrElse(1) { "" }}"
                            }
                            else -> ""
                        }
                    }
                    add(mapOf(
                        "id" to audioId,
                        "name" to cursor.getString(1).orEmpty(),
                        "size" to if (cursor.isNull(2)) null else cursor.getLong(2),
                        "directory" to directory,
                        "uri" to ContentUris.withAppendedId(audio, audioId).toString(),
                    ))
                }
            }
        }
    }

    private companion object {
        const val REQUEST = 8621
        const val AUDIO_PERMISSION = 8622
    }
}
