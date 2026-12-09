package app.pingo.pingo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.IBinder

/**
 * Native call UI pieces Flutter can't do while Pingo is closed or in the background:
 *  - the full-screen "Incoming call" ringing notification (shown from a push while Pingo is closed)
 *  - the "Call in progress" foreground service that keeps the microphone/camera allowed when
 *    you leave Pingo during a call.
 * Notifications never show names or message content (privacy, ADR-013).
 */
object CallNotifications {
    const val CH_INCOMING = "pingo_incoming_calls"
    const val CH_ONGOING = "pingo_ongoing_call"
    const val CH_MESSAGES = "messages"
    const val CH_CALLS_LEGACY = "calls"
    const val ID_INCOMING = 4101
    const val ID_ONGOING = 4102
    const val EXTRA_CALL = "pingo_call"

    fun channels(ctx: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        val ring = NotificationChannel(CH_INCOMING, "Incoming calls", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Rings when someone calls you on Pingo"
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            )
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 800, 600, 800, 600)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        val ongoing = NotificationChannel(CH_ONGOING, "Ongoing call", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shown while you're in a call"
            setSound(null, null)
        }
        val messages = NotificationChannel(CH_MESSAGES, "Messages", NotificationManager.IMPORTANCE_HIGH)
        val calls = NotificationChannel(CH_CALLS_LEGACY, "Call alerts", NotificationManager.IMPORTANCE_HIGH)
        nm.createNotificationChannels(listOf(ring, ongoing, messages, calls))
    }

    private fun openApp(ctx: Context, call: Boolean, req: Int): PendingIntent {
        val i = Intent(ctx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (call) putExtra(EXTRA_CALL, true)
        }
        return PendingIntent.getActivity(ctx, req, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    @Suppress("DEPRECATION")
    private fun builder(ctx: Context, channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, channel) else Notification.Builder(ctx)

    private const val PREFS = "pingo_push"

    fun setPushKey(ctx: Context, key: String) =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("key", key).apply()

    fun pushKey(ctx: Context): String? = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("key", null)

    /** Opens a sealed payload (AES-256-GCM, key made on this phone). Null if it can't. */
    fun openSealedJson(ctx: Context, sealed: String?): org.json.JSONObject? {
        if (sealed.isNullOrEmpty()) return null
        return try {
            val key = android.util.Base64.decode(pushKey(ctx) ?: return null, android.util.Base64.DEFAULT)
            val raw = android.util.Base64.decode(sealed, android.util.Base64.DEFAULT)
            val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(javax.crypto.Cipher.DECRYPT_MODE, javax.crypto.spec.SecretKeySpec(key, "AES"), javax.crypto.spec.GCMParameterSpec(128, raw, 0, 12))
            org.json.JSONObject(String(cipher.doFinal(raw, 12, raw.size - 12), Charsets.UTF_8))
        } catch (_: Exception) {
            null
        }
    }

    /** A new message: "Lerato Nkosi — New message" (one notification per chat, newest wins). */
    fun showMessage(ctx: Context, title: String, body: String, convId: String) {
        channels(ctx)
        val n = builder(ctx, CH_MESSAGES)
            .setSmallIcon(R.drawable.ic_stat_pingo)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(openApp(ctx, false, 10))
            .build()
        try {
            ctx.getSystemService(NotificationManager::class.java).notify("m:$convId", 1, n)
        } catch (_: SecurityException) { }
    }

    /** "Missed voice call" from someone, left in the notification shade. */
    fun showMissed(ctx: Context, title: String, body: String) {
        channels(ctx)
        val n = builder(ctx, CH_CALLS_LEGACY)
            .setSmallIcon(R.drawable.ic_stat_pingo)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_MISSED_CALL)
            .setAutoCancel(true)
            .setContentIntent(openApp(ctx, false, 11))
            .build()
        try {
            ctx.getSystemService(NotificationManager::class.java).notify("missed:$title", 2, n)
        } catch (_: SecurityException) { }
    }

    /** Opens the sealed caller label (AES-256-GCM, key made on this phone). Null if it can't. */
    fun openSealed(ctx: Context, sealed: String?): Pair<String, String>? {
        if (sealed.isNullOrEmpty()) return null
        return try {
            val key = android.util.Base64.decode(pushKey(ctx) ?: return null, android.util.Base64.DEFAULT)
            val raw = android.util.Base64.decode(sealed, android.util.Base64.DEFAULT)
            val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                javax.crypto.Cipher.DECRYPT_MODE,
                javax.crypto.spec.SecretKeySpec(key, "AES"),
                javax.crypto.spec.GCMParameterSpec(128, raw, 0, 12)
            )
            val json = org.json.JSONObject(String(cipher.doFinal(raw, 12, raw.size - 12), Charsets.UTF_8))
            Pair(json.optString("t"), json.optString("b"))
        } catch (_: Exception) {
            null
        }
    }

    fun showIncoming(ctx: Context, caller: String? = null, detail: String? = null) {
        channels(ctx)
        val open = openApp(ctx, true, 1)
        val decline = PendingIntent.getBroadcast(
            ctx, 2, Intent(ctx, CallActionReceiver::class.java).setAction("decline"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val b = builder(ctx, CH_INCOMING)
            .setSmallIcon(R.drawable.ic_stat_pingo)
            .setContentTitle(if (caller.isNullOrBlank()) "Incoming Pingo call" else caller)
            .setContentText(if (caller.isNullOrBlank()) "Tap to answer" else "${detail ?: "Pingo call"} · Pingo")
            .setCategory(Notification.CATEGORY_CALL)
            .setPriority(Notification.PRIORITY_MAX)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(true)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .addAction(Notification.Action.Builder(null, "Decline", decline).build())
            .addAction(Notification.Action.Builder(null, "Answer", open).build())
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(60_000)
        if (Build.VERSION.SDK_INT < 26) {
            @Suppress("DEPRECATION")
            b.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).build())
        }
        val n = b.build()
        n.flags = n.flags or Notification.FLAG_INSISTENT // keep ringing until answered/declined/timed out
        try {
            ctx.getSystemService(NotificationManager::class.java).notify(ID_INCOMING, n)
        } catch (_: SecurityException) { /* notifications not allowed */ }
    }

    fun cancelIncoming(ctx: Context) {
        ctx.getSystemService(NotificationManager::class.java).cancel(ID_INCOMING)
    }

    fun ongoing(ctx: Context, video: Boolean): Notification {
        channels(ctx)
        return builder(ctx, CH_ONGOING)
            .setSmallIcon(R.drawable.ic_stat_pingo)
            .setContentTitle(if (video) "Pingo video call in progress" else "Pingo call in progress")
            .setContentText("Tap to return to the call")
            .setCategory(Notification.CATEGORY_CALL)
            .setOngoing(true)
            .setContentIntent(openApp(ctx, false, 3))
            .build()
    }
}

/** "Decline" on the ringing notification: stops the ringing. (The call ends for the caller
 *  when it times out, or when you open Pingo and decline there.) */
class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        CallNotifications.cancelIncoming(ctx)
    }
}

/** Receives Pingo's data-only pushes ("call" / "call_end") even while Pingo is closed. */
class PingoPushReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        when (intent.extras?.getString("kind")) {
            "call" -> {
                val label = CallNotifications.openSealed(ctx, intent.extras?.getString("p"))
                CallNotifications.showIncoming(ctx, label?.first, label?.second)
            }
            "call_end" -> {
                CallNotifications.cancelIncoming(ctx)
                val j = CallNotifications.openSealedJson(ctx, intent.extras?.getString("p"))
                if (j != null && j.optString("m") == "1") CallNotifications.showMissed(ctx, j.optString("t"), j.optString("b"))
            }
            "message" -> {
                // Phones with a key get data only (the system shows nothing by itself).
                val j = CallNotifications.openSealedJson(ctx, intent.extras?.getString("p"))
                if (j != null) {
                    CallNotifications.showMessage(ctx, j.optString("t"), j.optString("b"), j.optString("c"))
                } else if (!intent.extras?.getString("p").isNullOrEmpty()) {
                    CallNotifications.showMessage(ctx, "Pingo", "New message", "x")
                }
            }
        }
    }
}

/** Keeps microphone (and camera) access while you're in a call and Pingo is in the background. */
class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val video = intent?.getBooleanExtra("video", false) ?: false
        val n = CallNotifications.ongoing(this, video)
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                if (video) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                startForeground(CallNotifications.ID_ONGOING, n, type)
            } else {
                startForeground(CallNotifications.ID_ONGOING, n)
            }
        } catch (_: Exception) {
            // e.g. camera type refused: fall back to microphone only.
            try {
                if (Build.VERSION.SDK_INT >= 30) startForeground(CallNotifications.ID_ONGOING, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } catch (_: Exception) { stopSelf() }
        }
        return START_NOT_STICKY
    }
}
