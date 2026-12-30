package com.andalus.aqar

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var deepLinkChannel: MethodChannel? = null
    private var pendingInitialLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aqar/push_privacy")
            .setMethodCallHandler { call, result ->
                if (call.method == "clearDeliveredNotifications") {
                    (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancelAll()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/deeplink")
        deepLinkChannel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getInitialLink") {
                val link = pendingInitialLink
                pendingInitialLink = null
                result.success(link)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createDefaultNotificationChannel()
        extractSupportedDeepLink(intent)?.let { pendingInitialLink = it }
        logNavigationBar("onCreate/afterSuper")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractSupportedDeepLink(intent) ?: return
        val channel = deepLinkChannel
        if (channel != null) {
            channel.invokeMethod("onLink", link)
        } else {
            pendingInitialLink = link
        }
    }

    private fun extractSupportedDeepLink(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return null
        val uri: Uri = intent.data ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme == "aqar") {
            return uri.toString()
        }
        val host = uri.host?.lowercase() ?: return null
        val path = uri.path ?: ""
        if (scheme == "https" &&
            host == "aqarat-alanbar.web.app" &&
            (path == "/ref" ||
                path.startsWith("/ref/") ||
                path.startsWith("/referral") ||
                path.startsWith("/property/") ||
                path.startsWith("/office/") ||
                path.startsWith("/project/") ||
                path.startsWith("/booking/"))
        ) {
            return uri.toString()
        }
        if (scheme == "https" &&
            host == "aysar93.github.io" &&
            (path == "/aqar-anbar/ref" ||
                path.startsWith("/aqar-anbar/ref/") ||
                path.startsWith("/aqar-pages/"))
        ) {
            return uri.toString()
        }
        return null
    }

    private fun createDefaultNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                "aqar_notifications",
                "إشعارات عقارات الانبار",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "إشعارات العقارات والمكاتب والحجوزات والمحادثات"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        window.decorView.post { logNavigationBar("firstFlutterFrame/posted") }
    }

    override fun onResume() {
        super.onResume()
        window.decorView.post { logNavigationBar("onResume/posted") }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            window.decorView.post { logNavigationBar("windowVisible/posted") }
        }
    }

    // Temporary read-only diagnostics: do not change any window settings.
    @Suppress("DEPRECATION")
    private fun logNavigationBar(stage: String) {
        val color = window.navigationBarColor
        val contrast = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced.toString()
        } else {
            "unsupported"
        }
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        Log.i(
            "AqarNavProbe",
            "stage=$stage sdk=${Build.VERSION.SDK_INT} " +
                "color=0x${Integer.toHexString(color).padStart(8, '0')} " +
                "contrastEnforced=$contrast " +
                "lightNavigationBars=${controller.isAppearanceLightNavigationBars} " +
                "hasWindowFocus=${window.decorView.hasWindowFocus()}"
        )
    }
}
