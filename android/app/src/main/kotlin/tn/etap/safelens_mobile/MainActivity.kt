package tn.etap.safelens_mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.view.WindowManager
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var asked: MethodChannel.Result? = null
    private var alarm: MediaPlayer? = null
    private var volumeBefore: Int? = null

    private val audio get() = getSystemService(AudioManager::class.java)
    private val manager get() = getSystemService(NotificationManager::class.java)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safelens/device").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    // « Google Pixel 9 Pro XL » : affiché dans la liste des appareils connectés.
                    "name" -> result.success("${Build.MANUFACTURER.replaceFirstChar { it.uppercase() }} ${Build.MODEL}")
                    // Ouvre l'application d'authentification du téléphone, et rien d'autre.
                    "openAuthenticator" -> result.success(open(call.argument<String>("url"), "otpauth"))
                    // Lien https vers le site de ntfy ou le Play Store.
                    "openLink" -> result.success(open(call.argument<String>("url"), "https"))
                    // Numéro d'urgence : ouvre le clavier d'appel, l'utilisateur confirme.
                    "call" -> result.success(open("tel:" + (call.argument<String>("number") ?: ""), "tel", Intent.ACTION_DIAL))
                    "alertsAllowed" -> ask(result)
                    "alert" -> {
                        show(call.argument<String>("id") ?: "", call.argument<String>("title") ?: "DerrickSafe", call.argument<String>("body") ?: "")
                        result.success(null)
                    }
                    "clearAlerts" -> {
                        manager.cancelAll()
                        result.success(null)
                    }
                    "alarm" -> result.success(startAlarm(call.argument<String>("asset") ?: ""))
                    "alarmStop" -> {
                        stopAlarm()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun open(url: String?, scheme: String, action: String = Intent.ACTION_VIEW): Boolean {
        val uri = Uri.parse(url ?: "")
        return uri.scheme == scheme && try {
            startActivity(Intent(action, uri))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /** Android 13 et plus demande l'accord ; avant, il est donné à l'installation. */
    private fun ask(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            return result.success(manager.areNotificationsEnabled())
        }
        asked?.success(false)
        asked = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != ASK) return
        asked?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asked = null
    }

    private fun show(id: String, title: String, body: String) {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(ALERTS, "DerrickSafe", NotificationManager.IMPORTANCE_HIGH))
            Notification.Builder(this, ALERTS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val tap = Intent(this, MainActivity::class.java).putExtra(ALERTS, id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val notification = builder
            .setSmallIcon(R.drawable.ic_alert)
            .setColor(0xFFFF6B1A.toInt())
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(this, id.hashCode(), tap, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .build()
        manager.notify(id.hashCode(), notification)
    }

    /** Alerte touchée : l'application montre l'onglet Alertes. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(ALERTS)?.let { channel?.invokeMethod("alertTapped", it) }
    }

    /** Alarme d'évacuation : elle passe par le volume « alarme », qui sonne même en silencieux, et garde l'écran allumé. */
    private fun startAlarm(asset: String): Boolean {
        stopAlarm()
        return try {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
            val player = MediaPlayer()
            alarm = player
            player.setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build(),
            )
            getAssets().openFd(key).use { player.setDataSource(it.fileDescriptor, it.startOffset, it.length) }
            player.isLooping = true
            player.prepare()
            raiseVolume()
            player.start()
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            true
        } catch (e: Exception) {
            stopAlarm()
            false
        }
    }

    /** Un volume trop bas est monté pendant l'alarme, puis remis comme avant. */
    private fun raiseVolume() {
        val now = audio.getStreamVolume(AudioManager.STREAM_ALARM)
        val wanted = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM) * 8 / 10
        if (now >= wanted) return
        try {
            audio.setStreamVolume(AudioManager.STREAM_ALARM, wanted, 0)
            volumeBefore = now
        } catch (e: SecurityException) {
            // « Ne pas déranger » interdit de le changer : l'alarme sonne au volume choisi.
        }
    }

    private fun stopAlarm() {
        alarm?.release()
        alarm = null
        volumeBefore?.let {
            try {
                audio.setStreamVolume(AudioManager.STREAM_ALARM, it, 0)
            } catch (e: SecurityException) {
                // Rien à remettre si le téléphone le refuse.
            }
        }
        volumeBefore = null
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun onDestroy() {
        stopAlarm()
        super.onDestroy()
    }

    private companion object {
        const val ALERTS = "safelens.alerts"
        const val ASK = 4711
    }
}
