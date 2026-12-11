package com.control4free.data.network

import com.control4free.domain.repository.DiscoveryRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.withContext
import java.net.InetAddress
import java.net.NetworkInterface
import java.net.SocketException
import java.util.Collections
import java.util.Enumeration

/**
 * Discovers PS4 on local network by scanning /24 subnet.
 * Queries http://<ip>:4264/api/status with X-Control4Free-Launcher: 1 header.
 * Matches iOS Discovery.swift logic.
 */
class DiscoveryRepositoryImpl : DiscoveryRepository {

    companion object {
        const val PORT = 4264
        const val LAUNCHER_HEADER = "X-Control4Free-Launcher"
        const val TIMEOUT_MS = 1500L
    }

    override suspend fun scan(): Result<String> = withContext(Dispatchers.IO) {
        val networks = getLocalNetworks()
        if (networks.isEmpty()) return@withContext Result.success("")

        val client = okhttp3.OkHttpClient.Builder()
            .connectTimeout(TIMEOUT_MS, java.util.concurrent.TimeUnit.MILLISECONDS)
            .readTimeout(TIMEOUT_MS, java.util.concurrent.TimeUnit.MILLISECONDS)
            .writeTimeout(TIMEOUT_MS, java.util.concurrent.TimeUnit.MILLISECONDS)
            .build()

        val targets = mutableListOf<String>()
        for ((base, own) in networks) {
            for (last in 1..254) {
                if (last != own) {
                    val ip = base or last
                    val ipStr = formatIp(ip)
                    targets.add("$ipStr:$PORT")
                }
            }
        }

        // Fire all requests concurrently
        val results = targets.map { target ->
            async(Dispatchers.IO) {
                val url = "http://$target/api/status"
                val request = okhttp3.Request.Builder()
                    .url(url)
                    .addHeader(LAUNCHER_HEADER, "1")
                    .build()
                try {
                    val response = client.newCall(request).execute()
                    response.use {
                        if (it.isSuccessful) {
                            val body = it.body?.string() ?: ""
                            if (body.contains("\"application\"") && body.contains("Control4Free")) {
                                target
                            } else null
                        } else null
                    }
                } catch (e: Exception) {
                    null
                }
            }
        }.awaitAll()

        client.connectionPool.evictAll()

        val found = results.find { it != null } ?: ""
        Result.success(found)
    }

    private fun getLocalNetworks(): List<Pair<Int, Int>> {
        val result = mutableListOf<Pair<Int, Int>>()
        try {
            val interfaces = Collections.list<NetworkInterface>(NetworkInterface.getNetworkInterfaces())
            for (iface in interfaces) {
                val name = iface.name
                if (!name.startsWith("wlan") && !name.startsWith("eth") && !name.startsWith("ap")) continue
                if (!iface.isUp || iface.isLoopback) continue

                val addresses = Collections.list<InetAddress>(iface.inetAddresses)
                for (addr in addresses) {
                    if (addr is java.net.Inet4Address) {
                        val ip = ipToInt(addr)
                        val base = ip and 0xFFFFFF00.toInt()
                        val own = ip and 0xFF
                        result.add(base to own)
                    }
                }
            }
        } catch (e: SocketException) {
            e.printStackTrace()
        }
        return result
    }

    private fun ipToInt(addr: InetAddress): Int {
        val bytes = addr.address
        return ((bytes[0].toInt() and 0xFF) shl 24) or
               ((bytes[1].toInt() and 0xFF) shl 16) or
               ((bytes[2].toInt() and 0xFF) shl 8) or
               (bytes[3].toInt() and 0xFF)
    }

    private fun formatIp(ip: Int): String {
        return "${(ip shr 24) and 0xFF}.${(ip shr 16) and 0xFF}.${(ip shr 8) and 0xFF}.${ip and 0xFF}"
    }
}