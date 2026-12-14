package com.control4free.controller

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest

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
}
