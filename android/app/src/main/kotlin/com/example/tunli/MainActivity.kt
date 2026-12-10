package com.example.tunli

import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.TunliAudioServiceLifecycle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var importFolders: ImportFolders? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (importFolders?.onResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        importFolders?.onPermissionResult(requestCode, grantResults)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        importFolders = ImportFolders(this, MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tunli.import/folders",
        ))
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tunli.playback/service",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "exitForeground" -> {
                    TunliAudioServiceLifecycle.exitForeground()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
