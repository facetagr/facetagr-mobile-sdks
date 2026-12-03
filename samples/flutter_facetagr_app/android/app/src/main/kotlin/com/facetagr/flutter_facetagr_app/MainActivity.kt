package com.facetagr.flutter_facetagr_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private val sdkChannelHandler by lazy {
        FaceTagrFlutterChannelHandler(applicationContext)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        sdkChannelHandler.register(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        sdkChannelHandler.shutdownWorker()
        super.onDestroy()
    }
}
