package app.pingo.pingo

import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity: needed by the fingerprint / face prompt (chat lock).
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CallNotifications.channels(this)
        handleCallIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleCallIntent(intent)
    }

    // Opened from the ringing notification: show Pingo over the lock screen for this call only.
    private fun handleCallIntent(i: Intent?) {
        if (i?.getBooleanExtra(CallNotifications.EXTRA_CALL, false) == true) lockScreen(true)
    }

    @Suppress("DEPRECATION")
    private fun lockScreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            val f = android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(f) else window.clearFlags(f)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pingo/calls").setMethodCallHandler { call, result ->
            when (call.method) {
                "startCallService" -> {
                    val i = Intent(this, CallService::class.java).putExtra("video", call.argument<Boolean>("video") == true)
                    try {
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "stopCallService" -> {
                    stopService(Intent(this, CallService::class.java))
                    lockScreen(false)
                    result.success(true)
                }
                "getPushKey" -> result.success(CallNotifications.pushKey(this))
                "setPushKey" -> {
                    CallNotifications.setPushKey(this, call.argument<String>("key") ?: "")
                    result.success(true)
                }
                "cancelIncoming" -> {
                    CallNotifications.cancelIncoming(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
