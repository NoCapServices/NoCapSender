package com.nocapsender.nocapsender

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var platformBridge: PlatformBridgeHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        platformBridge = PlatformBridgeHandler(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        ).apply {
            handleIncomingIntent(intent, isInitial = true)
        }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.nocapsender/qr_scanner",
            QrScannerViewFactory(this) { platformBridge },
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        platformBridge?.handleIncomingIntent(intent, isInitial = false)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        platformBridge?.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        platformBridge?.dispose()
        platformBridge = null
        super.onDestroy()
    }
}
