package tn.etap.safelens_mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var asked: MethodChannel.Result? = null

    /** Dernier lien « safelens:// », gardé jusqu'à ce que l'application soit prête. */
    private var link: String? = null

    private val manager get() = getSystemService(NotificationManager::class.java)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Rouvrir DerrickSafe depuis les applications récentes ne rejoue pas l'ancien lien.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) link = linkOf(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safelens/device").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    // « Google Pixel 9 Pro XL » : affiché dans la liste des appareils connectés.
                    "name" -> result.success("${Build.MANUFACTURER.replaceFirstChar { it.uppercase() }} ${Build.MODEL}")
                    // Ouvre l'application d'authentification du téléphone, et rien d'autre.
                    "openAuthenticator" -> result.success(open(call.argument<String>("url"), "otpauth"))
                    // Page https, dans le navigateur.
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
                    "takeLink" -> {
                        result.success(link)
                        link = null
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
        linkOf(intent)?.let {
            link = it
            channel?.invokeMethod("linkOpened", null)
        }
    }

    private fun linkOf(intent: Intent): String? = intent.data?.takeIf { it.scheme == "safelens" }?.toString()

    private companion object {
        const val ALERTS = "safelens.alerts"
        const val ASK = 4711
    }
}
