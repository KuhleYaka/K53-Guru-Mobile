package za.co.k53guru.k53_guru

import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val blurs = HashMap<String, BackgroundBlur>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Background blur for the camera in live classes.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "k53guru/blur").setMethodCallHandler { call, result ->
            try {
                val id = call.argument<String>("trackId")
                if (id == null) {
                    result.error("args", "trackId missing", null)
                    return@setMethodCallHandler
                }
                val track = FlutterWebRTCPlugin.sharedSingleton?.getLocalTrack(id) as? LocalVideoTrack
                if (track == null) {
                    result.error("track", "Camera track not found", null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "enable" -> {
                        if (!blurs.containsKey(id)) {
                            val blur = BackgroundBlur()
                            blurs[id] = blur
                            track.addProcessor(blur)
                        }
                        result.success(true)
                    }
                    "disable" -> {
                        blurs.remove(id)?.let {
                            track.removeProcessor(it)
                            it.close()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("blur", e.message, null)
            }
        }
    }
}
