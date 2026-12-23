package tn.etap.safelens_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safelens/device").setMethodCallHandler { call, result ->
            when (call.method) {
                // « Google Pixel 9 Pro XL » : affiché dans la liste des appareils connectés.
                "name" -> result.success("${Build.MANUFACTURER.replaceFirstChar { it.uppercase() }} ${Build.MODEL}")
                // Ouvre l'application d'authentification du téléphone, et rien d'autre.
                "openAuthenticator" -> {
                    val uri = Uri.parse(call.argument<String>("url") ?: "")
                    result.success(
                        uri.scheme == "otpauth" && try {
                            startActivity(Intent(Intent.ACTION_VIEW, uri))
                            true
                        } catch (e: ActivityNotFoundException) {
                            false
                        }
                    )
                }
                else -> result.notImplemented()
            }
        }
    }
}
