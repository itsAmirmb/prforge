package com.prforge.prforge

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

// Keeps the app alive while a rest timer is counting down.

// When the screen turns off Android may freeze a cached app, so the Dart timer
// that speaks the next set stops firing even though the exact rest alarm still
// beeps and vibrates. A foreground service is not frozen, and a partial wake
// lock keeps the CPU awake, so the Dart timer (and flutter_tts) keep working
// with the screen off too.

// Started/stopped from MainActivity; Dart side: core/feedback/feedback_service.dart.
class RestTimerService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private val stopRunnable = Runnable { stopSelf() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
        wakeLock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "prforge:rest-timer")
            ?.apply {
                setReferenceCounted(false)
                acquire(HARD_MAX_MILLIS)
            }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startInForeground(buildNotification())
        // Safety net: if Dart never stops the service (workout screen closed,
        // app killed mid-announcement, ...), stop it by itself instead of
        // holding the wake lock forever. The 5 minute tail leaves room for the
        // spoken announcement to finish.
        handler.removeCallbacks(stopRunnable)
        val endsAt = intent?.getLongExtra(EXTRA_ENDS_AT, 0L) ?: 0L
        val keepUntil = if (endsAt > 0L) {
            endsAt + TAIL_MILLIS
        } else {
            System.currentTimeMillis() + HARD_MAX_MILLIS
        }
        val delay = (keepUntil - System.currentTimeMillis()).coerceIn(0L, HARD_MAX_MILLIS)
        handler.postDelayed(stopRunnable, delay)
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The app was swiped away: there is no rest left to announce.
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        handler.removeCallbacks(stopRunnable)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    private fun startInForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val manager =
            getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Silent, low priority: the timer itself must not beep.
            val channel = NotificationChannel(
                CHANNEL_ID, "Rest timer", NotificationManager.IMPORTANCE_LOW
            ).apply {
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            }
            manager?.createNotificationChannel(channel)
        }
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("Rest timer")
            .setContentText("The next set is announced when the rest ends")
            .setOngoing(true)
            .setContentIntent(open)
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "rest_timer"
        private const val NOTIFICATION_ID = 40
        private const val EXTRA_ENDS_AT = "endsAtMillis"

        // How long after the rest was due to end the service may keep running,
        // so the spoken announcement can finish.
        private const val TAIL_MILLIS = 5 * 60 * 1000L

        // Hard cap on how long the wake lock can ever be held.
        private const val HARD_MAX_MILLIS = 30 * 60 * 1000L

        fun start(context: Context, endsAtMillis: Long) {
            val intent = Intent(context, RestTimerService::class.java)
                .putExtra(EXTRA_ENDS_AT, endsAtMillis)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, RestTimerService::class.java))
        }
    }
}
