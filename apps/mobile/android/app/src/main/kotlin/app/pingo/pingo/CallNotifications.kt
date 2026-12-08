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

    fun showIncoming(ctx: Context) {
        channels(ctx)
        val open = openApp(ctx, true, 1)
        val decline = PendingIntent.getBroadcast(
            ctx, 2, Intent(ctx, CallActionReceiver::class.java).setAction("decline"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val b = builder(ctx, CH_INCOMING)
            .setSmallIcon(R.drawable.ic_stat_pingo)
            .setContentTitle("Incoming Pingo call")
            .setContentText("Tap to answer")
            .setCategory(Notification.CATEGORY_CALL)
            .setPriority(Notification.PRIORITY_MAX)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(true)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .addAction(Notification.Action.Builder(null, "Decline", decline).build())
            .addAction(Notification.Action.Builder(null, "Answer", open).build())
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(45_000)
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
            "call" -> CallNotifications.showIncoming(ctx)
            "call_end" -> CallNotifications.cancelIncoming(ctx)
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
