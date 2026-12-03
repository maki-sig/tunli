package com.example.tunli

import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.TunliAudioServiceLifecycle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
