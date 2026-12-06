package com.devicemesh.devicemesh

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // One engine for the whole process, not one per activity. Android recreates
    // the activity for changes the manifest can't opt out of, such as new
    // wallpaper colours being applied to the app, which also happens just after
    // a fresh install. With an engine per activity that restarted the app, and
    // the running mesh with it, and the camera plugin crashed when an answer
    // reached the engine it had just been detached from. Now a recreated
    // activity attaches to the same running engine.
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        FlutterEngineCache.getInstance().get(ENGINE_ID)
            ?: FlutterEngine(context.applicationContext).also {
                it.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
                FlutterEngineCache.getInstance().put(ENGINE_ID, it)
            }

    override fun shouldDestroyEngineWithHost(): Boolean = false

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

    private companion object {
        const val ENGINE_ID = "main"
    }
}
