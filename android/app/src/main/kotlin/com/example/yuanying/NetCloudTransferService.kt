package com.example.yuanying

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

/**
 * 网盘上传、跨盘和直写下载期间的最小前台保活。
 *
 * 只接收任务数量和已脱敏的进度文案，不接触账号、URL 或文件路径。通知栏的
 * “打开源影”仅把已有 Activity 带回前台，不创建第二份 Flutter 引擎。
 */
class NetCloudTransferService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private var active = 0
    private val renew = object : Runnable {
        override fun run() {
            if (active <= 0) return
            renewWakeLock()
            main.postDelayed(this, WAKE_RENEW_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val requested = intent?.getIntExtra(EXTRA_ACTIVE, 0)?.coerceIn(0, 10000) ?: 0
        if (requested <= 0) {
            finish()
            return START_NOT_STICKY
        }
        val uploads = intent?.getIntExtra(EXTRA_UPLOADS, 0)?.coerceIn(0, 10000) ?: 0
        val rapid = intent?.getIntExtra(EXTRA_RAPID, 0)?.coerceIn(0, 10000) ?: 0
        val progress = intent?.getIntExtra(EXTRA_PROGRESS, -1)?.coerceIn(-1, 100) ?: -1
        val text = intent?.getStringExtra(EXTRA_TEXT).orEmpty().take(240)
        show(uploads, rapid, progress, text)
        active = 1
        renewWakeLock()
        main.removeCallbacks(renew)
        main.postDelayed(renew, WAKE_RENEW_MS)
        return START_NOT_STICKY
    }

    private fun show(
        uploads: Int,
        rapid: Int,
        progress: Int,
        text: String,
    ) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.getNotificationChannel(CHANNEL_ID) == null
        ) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "网盘传输",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "网盘上传、跨盘与下载进度"
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                },
            )
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val content = if (launch == null) {
            null
        } else {
            PendingIntent.getActivity(
                this,
                0,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val title = when {
            uploads > 0 && rapid > 0 -> "源影 · 上传与跨盘传输"
            uploads > 0 -> "源影 · 网盘上传"
            rapid > 0 -> "源影 · 网盘跨盘传输"
            else -> "源影 · 网盘下载"
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text.ifEmpty { "正在准备网盘传输" })
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setProgress(100, progress.coerceAtLeast(0), progress < 0)
        if (content != null) builder.setContentIntent(content)
        val notification = builder.build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun renewWakeLock() {
        if (wakeLock == null) {
            wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "YuanYing:NetCloudTransfer")
                .apply { setReferenceCounted(false) }
        }
        wakeLock?.acquire(WAKE_LEASE_MS)
    }

    private fun finish() {
        active = 0
        main.removeCallbacks(renew)
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        main.removeCallbacks(renew)
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "net_cloud_transfer"
        private const val NOTIFICATION_ID = 0x5949
        private const val EXTRA_ACTIVE = "active"
        private const val EXTRA_UPLOADS = "uploads"
        private const val EXTRA_RAPID = "rapid"
        private const val EXTRA_PROGRESS = "progress"
        private const val EXTRA_TEXT = "text"
        private const val WAKE_LEASE_MS = 10 * 60 * 1000L
        private const val WAKE_RENEW_MS = 5 * 60 * 1000L

        fun update(context: Context, arguments: Map<*, *>) {
            val active = (arguments["active"] as? Number)?.toInt() ?: 0
            val intent = Intent(context, NetCloudTransferService::class.java).apply {
                putExtra(EXTRA_ACTIVE, active.coerceIn(0, 10000))
                putExtra(
                    EXTRA_UPLOADS,
                    ((arguments["uploads"] as? Number)?.toInt() ?: 0).coerceIn(0, 10000),
                )
                putExtra(
                    EXTRA_RAPID,
                    ((arguments["rapid"] as? Number)?.toInt() ?: 0).coerceIn(0, 10000),
                )
                putExtra(
                    EXTRA_PROGRESS,
                    ((arguments["progress"] as? Number)?.toInt() ?: -1).coerceIn(-1, 100),
                )
                putExtra(
                    EXTRA_TEXT,
                    (arguments["text"] as? String).orEmpty().take(240),
                )
            }
            if (active > 0) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } else {
                context.stopService(intent)
            }
        }
    }
}
