package dev.remotetv.remote_tv

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.remotetv/multicast"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                    if (wifi != null) {
                        if (multicastLock == null) {
                            multicastLock = wifi.createMulticastLock("remote_tv_mdns").apply {
                                setReferenceCounted(false)
                            }
                        }
                        if (multicastLock?.isHeld == false) {
                            multicastLock?.acquire()
                        }
                    }
                    result.success(null)
                }
                "release" -> {
                    if (multicastLock?.isHeld == true) {
                        multicastLock?.release()
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (multicastLock?.isHeld == true) {
            multicastLock?.release()
        }
        super.onDestroy()
    }
}
