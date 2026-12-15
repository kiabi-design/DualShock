package com.control4free.controller

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Build

/**
 * Android-only plumbing. A PS4 Wi-Fi without internet access is "unvalidated": Android then sends app traffic over
 * mobile data and the LAN address of the console is unreachable. Binding the process to the Wi-Fi network fixes that
 * (iOS does it automatically).
 */
object NetworkBinder {
    private var callback: ConnectivityManager.NetworkCallback? = null

    fun start(context: Context) {
        if (callback != null) return
        try {
            val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .build()
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    try { cm.bindProcessToNetwork(network) } catch (e: Exception) { /* ignore */ }
                }

                override fun onLost(network: Network) {
                    try { cm.bindProcessToNetwork(null) } catch (e: Exception) { /* ignore */ }
                }
            }
            cm.requestNetwork(request, cb)
            callback = cb
        } catch (e: Exception) {
            // Missing permission or no Wi-Fi hardware: fall back to the default routing.
        }
    }

    private var wifiLock: WifiManager.WifiLock? = null

    /**
     * Wi-Fi power saving batches packets and adds hundreds of ms of jitter, which looks like a dropped link.
     * Holding the low-latency lock while the pad is open keeps the radio awake.
     */
    @Suppress("DEPRECATION")
    fun holdLowLatency(context: Context) {
        if (wifiLock?.isHeld == true) return
        try {
            val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            else WifiManager.WIFI_MODE_FULL_HIGH_PERF
            wifiLock = wm.createWifiLock(mode, "control4free").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: Exception) { /* no permission or no Wi-Fi: nothing to hold */ }
    }

    fun releaseLowLatency() {
        try { wifiLock?.takeIf { it.isHeld }?.release() } catch (e: Exception) { /* ignore */ }
        wifiLock = null
    }
}
