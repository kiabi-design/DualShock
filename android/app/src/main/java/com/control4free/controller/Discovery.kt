package com.control4free.controller

import android.os.Handler
import android.os.Looper
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Dispatcher
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.json.JSONObject
import java.io.IOException
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * Looks for a PS4 running Control4Free by asking every address of the phone's own /24 network
 * for http://<ip>:4264/api/status. That endpoint is the launcher API and answers 403 unless the
 * request carries `X-Control4Free-Launcher: 1` (docs/protocol.md).
 */
object Discovery {
    const val port = 4264

    private data class Net(val base: Int, val own: Int)

    private val mobilePrefixes = listOf("rmnet", "ccmni", "pdp", "tun", "ppp", "dummy", "lo", "v4-", "clat", "p2p")

    /** (network address of the /24, the phone's own last octet) for Wi-Fi, hotspot and Ethernet interfaces. */
    private fun localNetworks(): List<Net> {
        val result = ArrayList<Net>()
        val interfaces = try { NetworkInterface.getNetworkInterfaces() } catch (e: Exception) { null } ?: return result
        for (nif in interfaces.toList()) {
            try {
                if (!nif.isUp || nif.isLoopback) continue
                val name = nif.name.lowercase()
                if (mobilePrefixes.any { name.startsWith(it) }) continue
                for (addr in nif.inetAddresses.toList()) {
                    if (addr !is Inet4Address || !addr.isSiteLocalAddress) continue
                    val b = addr.address
                    val ip = ((b[0].toInt() and 255) shl 24) or ((b[1].toInt() and 255) shl 16) or
                        ((b[2].toInt() and 255) shl 8) or (b[3].toInt() and 255)
                    result.add(Net(base = ip and 0xFFFFFF00.toInt(), own = ip and 0xFF))
                }
            } catch (e: Exception) {
                // Interface vanished while enumerating.
            }
        }
        return result.distinct()
    }

    fun scan(completion: (String?) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        val networks = localNetworks()
        if (networks.isEmpty()) {
            main.post { completion(null) }
            return
        }

        val dispatcher = Dispatcher().apply {
            maxRequests = 128
            maxRequestsPerHost = 128
        }
        val client = OkHttpClient.Builder()
            .dispatcher(dispatcher)
            .connectTimeout(1500, TimeUnit.MILLISECONDS)
            .readTimeout(1500, TimeUnit.MILLISECONDS)
            .callTimeout(1500, TimeUnit.MILLISECONDS)
            .retryOnConnectionFailure(false)
            .build()

        val targets = ArrayList<String>()
        for (net in networks) {
            for (last in 1..254) {
                if (last == net.own) continue
                val ip = net.base or last
                targets.add("${(ip ushr 24) and 255}.${(ip ushr 16) and 255}.${(ip ushr 8) and 255}.${ip and 255}")
            }
        }

        val pending = AtomicInteger(targets.size)
        val finished = AtomicBoolean(false)

        fun finish(host: String?) {
            if (!finished.compareAndSet(false, true)) return
            dispatcher.cancelAll()
            dispatcher.executorService.shutdown()
            main.post { completion(host) }
        }

        fun miss() {
            if (pending.decrementAndGet() <= 0) finish(null)
        }

        for (ip in targets) {
            val request = try {
                Request.Builder()
                    .url("http://$ip:$port/api/status")
                    .header("X-Control4Free-Launcher", "1")
                    .build()
            } catch (e: IllegalArgumentException) {
                miss()
                continue
            }
            client.newCall(request).enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = miss()

                override fun onResponse(call: Call, response: Response) {
                    var hit = false
                    try {
                        if (response.code == 200) {
                            val text = response.body?.string()
                            if (text != null) hit = JSONObject(text).optString("application") == "Control4Free"
                        }
                    } catch (e: Exception) {
                        hit = false
                    } finally {
                        response.close()
                    }
                    if (hit) finish("$ip:$port") else miss()
                }
            })
        }
    }
}
