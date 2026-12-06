package com.rogue.obd2diagnostic

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Wi-Fi OBD adapters run their own network without internet. Android then
 * prefers mobile data and connections to 192.168.0.10 fail. Binding the app
 * process to the Wi-Fi network sends all of the app's traffic over Wi-Fi
 * while an adapter is connected.
 *
 * Methods on "rogue/network": bindWifi -> Boolean, unbind.
 */
class WifiBindChannel(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "rogue/network")
    private var callback: ConnectivityManager.NetworkCallback? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "bindWifi" -> bindWifi(result)
            "unbind" -> {
                unbind()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun bindWifi(result: MethodChannel.Result) {
        unbind()
        var done = false
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                main.post {
                    if (done) return@post
                    done = true
                    result.success(cm.bindProcessToNetwork(network))
                }
            }

            override fun onLost(network: Network) {
                if (cm.boundNetworkForProcess == network) cm.bindProcessToNetwork(null)
            }
        }
        callback = cb
        try {
            cm.requestNetwork(request, cb)
        } catch (e: Exception) {
            callback = null
            result.error("network", e.message, null)
            return
        }
        main.postDelayed({
            if (!done) {
                done = true
                result.success(false)
            }
        }, 4000)
    }

    private fun unbind() {
        cm.bindProcessToNetwork(null)
        callback?.let {
            try { cm.unregisterNetworkCallback(it) } catch (_: Exception) {}
        }
        callback = null
    }

    fun dispose() {
        unbind()
        channel.setMethodCallHandler(null)
    }
}
