package com.jiang.voiceinputbridge

import com.jiang.voiceinputbridge.speech.SpeechEngineChannel
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    private var speechEngineChannel: SpeechEngineChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        speechEngineChannel = SpeechEngineChannel(
            activity = this,
            binaryMessenger = flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun onDestroy() {
        speechEngineChannel?.dispose()
        speechEngineChannel = null
        super.onDestroy()
    }
}
