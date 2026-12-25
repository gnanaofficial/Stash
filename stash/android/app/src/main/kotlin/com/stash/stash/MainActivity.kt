package com.stash.stash

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var nearby: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PhoneBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        nearby = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stash/nearby").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "watch" -> NearbyAlerts.watch(applicationContext, call.arguments as String) {
                        result.success(it)
                    }
                    // The alert that opened Stash, handed over once.
                    "opened" -> result.success(takeSpot(intent))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeSpot(intent)?.let { nearby?.invokeMethod("open", it) }
    }

    private fun takeSpot(intent: Intent?): String? {
        if (intent?.action != NearbyAlerts.OPEN) return null
        return intent.getStringExtra(NearbyAlerts.SPOT).also { intent.removeExtra(NearbyAlerts.SPOT) }
    }
}
