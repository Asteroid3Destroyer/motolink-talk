package jp.motolink.motolink_talk

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.BitmapFactory
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

class TouringCallService : Service() {
    companion object {
        const val LEGACY_CHANNEL_ID = "motolink_touring_call"
        const val CHANNEL_ID = "motolink_touring_call_v2"
        const val NOTIFICATION_ID = 4102
        const val ACTION_START = "jp.motolink.motolink_talk.ACTION_START"
        const val ACTION_UPDATE = "jp.motolink.motolink_talk.ACTION_UPDATE"
        const val ACTION_STOP = "jp.motolink.motolink_talk.ACTION_STOP"
        const val ACTION_TOGGLE_MUTE = "jp.motolink.motolink_talk.ACTION_TOGGLE_MUTE"
        const val EXTRA_ROOM_CODE = "room_code"
        const val EXTRA_STATUS = "status"

        @Volatile
        var onMuteToggleRequested: (() -> Unit)? = null
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var currentRoomCode: String = ""
    private var currentStatus: String = "ツーリング通話中（自動再接続有効）"
    private var callStartTimeMs: Long = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        acquireLocks()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                callStartTimeMs = 0L
                releaseLocks()
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_TOGGLE_MUTE -> {
                onMuteToggleRequested?.invoke()
                return START_STICKY
            }
            ACTION_UPDATE -> {
                val roomExtra = intent.getStringExtra(EXTRA_ROOM_CODE)
                if (!roomExtra.isNullOrEmpty()) {
                    currentRoomCode = roomExtra
                }
                currentStatus = intent.getStringExtra(EXTRA_STATUS) ?: currentStatus
                val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.notify(NOTIFICATION_ID, buildNotification())
                return START_STICKY
            }
            else -> {
                currentRoomCode = intent?.getStringExtra(EXTRA_ROOM_CODE) ?: currentRoomCode
                currentStatus = intent?.getStringExtra(EXTRA_STATUS) ?: currentStatus
                if (callStartTimeMs == 0L) {
                    callStartTimeMs = System.currentTimeMillis()
                }
                val notification = buildNotification()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    ServiceCompat.startForeground(
                        this,
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        releaseLocks()
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            // Remove legacy low-importance channel so updated devices show call status on lock screen.
            manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "ツーリンググループ通話",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "バックグラウンド通話と圏外復帰時の自動再接続を維持します"
                setSound(null, null)
                enableVibration(false)
                enableLights(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val toggleMuteIntent = Intent(this, TouringCallService::class.java).apply {
            action = ACTION_TOGGLE_MUTE
        }
        val toggleMutePendingIntent = PendingIntent.getService(
            this,
            1,
            toggleMuteIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val isMuted = currentStatus.contains("ミュート中")
        val muteActionIcon = if (isMuted) {
            android.R.drawable.ic_btn_speak_now
        } else {
            android.R.drawable.ic_lock_silent_mode
        }
        val muteActionLabel = if (isMuted) "マイクONにする" else "ミュート"

        val title = if (currentRoomCode.isNotEmpty()) {
            "MotoLink Talk [ROOM $currentRoomCode]"
        } else {
            "MotoLink Talk"
        }

        val largeIcon = try {
            BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher)
        } catch (_: Exception) {
            null
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(currentStatus)
            .setSmallIcon(android.R.drawable.stat_sys_headset)
            .setLargeIcon(largeIcon)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(pendingIntent)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .addAction(muteActionIcon, muteActionLabel, toggleMutePendingIntent)

        if (callStartTimeMs > 0L) {
            builder
                .setWhen(callStartTimeMs)
                .setShowWhen(true)
                .setUsesChronometer(true)
        }

        return builder.build()
    }

    private fun acquireLocks() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "MotoLinkTalk::TouringCallWakeLock"
                ).apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                @Suppress("DEPRECATION")
                wifiLock = wm.createWifiLock(
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF,
                    "MotoLinkTalk::TouringWifiLock"
                ).apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (_: Exception) {
            // Best-effort wake lock acquisition
        }
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
        try {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        } catch (_: Exception) {
        }
        wifiLock = null
    }
}
