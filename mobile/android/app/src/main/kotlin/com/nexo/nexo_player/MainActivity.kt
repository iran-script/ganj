package com.nexo.nexo_player

import android.content.pm.ApplicationInfo
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "nexo/build_config",
        ).setMethodCallHandler { call, result ->
            if (call.method == "isQaDebugBuild") {
                val isQaDebugBuild = packageName.endsWith(".test") &&
                    (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                result.success(isQaDebugBuild)
            } else {
                result.notImplemented()
            }
        }
    }
}
