package com.handwritingpad.handwriting_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PatternMatcher
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private val cm by lazy { getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager }
    private var pending: MethodChannel.Result? = null
    private var payload: String? = null
    private var callback: ConnectivityManager.NetworkCallback? = null
    private val started = AtomicBoolean(false)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "handwriting/setup")
            .setMethodCallHandler { call, result ->
                if (call.method != "configure") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < 29) {
                    result.error("version", "Setup requires Android 10 or newer.", null)
                } else if (pending != null) {
                    result.error("busy", "Setup is already running.", null)
                } else {
                    val ssid = call.argument<String>("ssid")
                    val pass = call.argument<String>("pass")
                    val uri = call.argument<String>("uri")
                    val code = call.argument<String>("code")
                    if (ssid.isNullOrEmpty() || pass == null || uri == null || code == null) {
                        result.error("input", "Missing setup details.", null)
                    } else {
                        pending = result
                        payload = JSONObject().put("ssid", ssid).put("pass", pass)
                            .put("uri", uri).put("code", code).toString()
                        val permission = if (Build.VERSION.SDK_INT >= 33)
                            Manifest.permission.NEARBY_WIFI_DEVICES else Manifest.permission.ACCESS_FINE_LOCATION
                        if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
                            if (Build.VERSION.SDK_INT in 29..32)
                                requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 7021)
                            else requestPermissions(arrayOf(permission), 7021)
                        } else requestPad()
                    }
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7021) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) requestPad()
            else finishSetup("permission", "Wi-Fi permission was denied.")
        }
    }

    @Suppress("MissingPermission")
    private fun requestPad() {
        if (Build.VERSION.SDK_INT < 29) return
        try {
            val spec = WifiNetworkSpecifier.Builder()
                .setSsidPattern(PatternMatcher("HWPAD-", PatternMatcher.PATTERN_PREFIX))
                .setWpa2Passphrase("handpad123").build()
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .setNetworkSpecifier(spec).build()
            started.set(false)
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    if (!started.compareAndSet(false, true)) return
                    val data = payload ?: return
                    Thread {
                        var error: String? = null
                        try {
                            val conn = network.openConnection(URL("http://192.168.4.1/configure"), Proxy.NO_PROXY) as HttpURLConnection
                            try {
                                conn.requestMethod = "POST"
                                conn.connectTimeout = 10000
                                conn.readTimeout = 10000
                                conn.instanceFollowRedirects = false
                                conn.doOutput = true
                                conn.setRequestProperty("Content-Type", "application/json")
                                conn.outputStream.use { it.write(data.toByteArray(Charsets.UTF_8)) }
                                val status = conn.responseCode
                                if (status != 200) error = "Pad rejected setup (HTTP $status)."
                            } finally { conn.disconnect() }
                        } catch (e: Exception) {
                            error = "Could not send setup. Check the pad and try again."
                        }
                        main.post { if (callback === this) finishSetup(if (error == null) null else "send", error) }
                    }.start()
                }
                override fun onUnavailable() {
                    main.post { if (callback === this) finishSetup("network", "Could not join the pad Wi-Fi. Check setup mode and try again.") }
                }
            }
            callback = cb
            cm.requestNetwork(request, cb, 60000)
        } catch (e: Exception) {
            finishSetup("network", "Could not request pad Wi-Fi. Check Wi-Fi and permissions.")
        }
    }

    private fun finishSetup(code: String?, message: String?) {
        val result = pending ?: return
        pending = null
        payload = null
        callback?.let { try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {} }
        callback = null
        if (code == null) result.success(true) else result.error(code, message, null)
    }

    override fun onDestroy() {
        if (pending != null) finishSetup("closed", "Setup was closed.")
        super.onDestroy()
    }
}
