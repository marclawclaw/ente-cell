package io.github.marclawclaw.ente_cell

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "people_game/device")
            .setMethodCallHandler { call, result ->
                val on = call.arguments == true
                when (call.method) {
                    "keepScreenOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (on) window.addFlags(flag) else window.clearFlags(flag)
                    }
                    "keepRunning" -> SyncService.set(this, on)
                    "backgroundUse" -> {
                        result.success(BackgroundUse.read(this))
                        return@setMethodCallHandler
                    }
                    "fixBackground" -> BackgroundUse.fix(this, call.arguments as String)
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(null)
            }
    }

    override fun onDestroy() {
        // Dart ends with the activity, and could not say that its work has stopped.
        SyncService.set(this, false)
        super.onDestroy()
    }
}
