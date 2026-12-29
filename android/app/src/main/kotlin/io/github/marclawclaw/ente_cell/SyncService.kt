package io.github.marclawclaw.ente_cell

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/**
 * Keeps the app going while it saves to Ente, or reads from it, and the user is
 * elsewhere. The work itself happens in Dart; this only tells Android not to cut
 * off the network, or pause or end the app.
 *
 * Needs no question to the user: without the permission for notifications, Android
 * runs the service all the same and only leaves the notification out.
 */
class SyncService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(NOTIFICATION, notification())
            }
        } catch (error: RuntimeException) {
            // Such as when the user has already left. The work goes on while it can.
            Log.w(TAG, "cannot go on in the background", error)
            stopSelf()
            return START_NOT_STICKY
        }
        // Dart repeats this while there is work, which starts the time again.
        val lock = wakeLock ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:sync")
            .apply { setReferenceCounted(false) }
        wakeLock = lock
        lock.acquire(LONGEST_MILLIS)
        // Without the app there is nothing left to do.
        return START_NOT_STICKY
    }

    /** Android ends services that run for hours, and expects them to comply. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    /** Swiping the app away ends the work too. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    private fun notification(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Syncing", NotificationManager.IMPORTANCE_LOW),
        )
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle("Syncing with Ente")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val TAG = "SyncService"
        private const val CHANNEL = "sync"
        private const val NOTIFICATION = 1
        private const val LONGEST_MILLIS = 30 * 60 * 1000L

        fun set(context: Context, on: Boolean) {
            val service = Intent(context, SyncService::class.java)
            if (!on) {
                context.stopService(service)
                return
            }
            try {
                // Not startForegroundService: that crashes the app if the work is over
                // before the service has come up. This works while the app is open.
                context.startService(service)
            } catch (error: IllegalStateException) {
                Log.w(TAG, "cannot go on in the background", error)
            }
        }
    }
}
