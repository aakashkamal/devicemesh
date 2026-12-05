package com.devicemesh.devicemesh

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Back on a running mesh must not destroy the activity (and the mesh
        // with it): send the app to the background instead, like a call app.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "devicemesh/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveToBackground" -> {
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    // Keeps the mesh alive in the background (see MeshService).
                    "startMeshService" -> {
                        try {
                            MeshService.start(this, call.argument<String>("text") ?: "Connected to a mesh")
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "stopMeshService" -> {
                        MeshService.stop(this)
                        result.success(null)
                    }
                    // Degrees the screen is turned from the device's natural
                    // orientation. 0 on phones; 90/270 on tablets whose
                    // natural orientation is landscape (the app is portrait).
                    "displayRotation" -> {
                        @Suppress("DEPRECATION")
                        val d = if (android.os.Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay
                        result.success((d?.rotation ?: 0) * 90)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
