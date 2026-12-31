package com.shipitandrei.remotetvplus.discovery

import android.content.Context
import android.net.wifi.WifiManager
import com.shipitandrei.remotetvplus.model.SamsungTV
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.SocketException
import java.net.URL
import java.nio.charset.StandardCharsets
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager
import java.security.cert.X509Certificate
import java.security.SecureRandom
import kotlin.math.min

class TVDiscovery(
    private val context: Context,
    private val scope: CoroutineScope
) {

    private val okHttpClient = createOkHttpClient()
    private var multicastLock: WifiManager.MulticastLock? = null

    fun discover(timeoutMs: Long = 5000): ReceiveChannel<SamsungTV> = Channel<SamsungTV>(Channel.UNLIMITED).apply { channel ->
        scope.launch {
            acquireMulticastLock()
            try {
                val bonjourHosts = discoverBonjour(timeoutMs)
                val ssdpHosts = discoverSSDP(timeoutMs)
                val subnetHosts = discoverSubnet()

                val allHosts = (bonjourHosts + ssdpHosts + subnetHosts).distinct()

                val batchSize = 12
                for (i in 0 until allHosts.size step batchSize) {
                    if (channel.isClosedForSend) break
                    val batch = allHosts.subList(i, min(i + batchSize, allHosts.size))
                    probeHosts(channel, batch)
                }
            } finally {
                releaseMulticastLock()
                channel.close()
            }
        }
    }

    private fun acquireMulticastLock() {
        val wifiManager = context.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicastLock = wifiManager.createMulticastLock("RemoteTVPlusDiscovery")
        multicastLock?.acquire()
    }

    private fun releaseMulticastLock() {
        multicastLock?.release()
        multicastLock = null
    }

    private fun discoverBonjour(timeoutMs: Long): List<String> {
        return emptyList()
    }

    private fun discoverSSDP(timeoutMs: Long): List<String> {
        val hosts = mutableSetOf<String>()
        val ssdpAddress = "239.255.255.250"
        val ssdpPort = 1900
        val message = "M-SEARCH * HTTP/1.1\r\n" +
                "HOST: $ssdpAddress:$ssdpPort\r\n" +
                "MAN: \"ssdp:discover\"\r\n" +
                "MX: 2\r\n" +
                "ST: urn:samsung.com:device:RemoteControlReceiver:1\r\n" +
                "\r\n"

        try {
            val socket = DatagramSocket()
            socket.soTimeout = timeoutMs.toInt()
            socket.setBroadcast(true)

            val group = InetAddress.getByName(ssdpAddress)
            val packet = DatagramPacket(
                message.toByteArray(StandardCharsets.UTF_8),
                message.length,
                group,
                ssdpPort
            )

            repeat(2) {
                socket.send(packet)
                Thread.sleep(100)
            }

            val buffer = ByteArray(4096)
            val responsePacket = DatagramPacket(buffer, buffer.size)
            val deadline = System.currentTimeMillis() + timeoutMs

            while (System.currentTimeMillis() < deadline) {
                try {
                    socket.receive(responsePacket)
                    val response = String(buffer, 0, responsePacket.length, StandardCharsets.UTF_8)
                    val location = response.split("\r\n")
                        .firstOrNull { it.lowercase().startsWith("location:") }
                        ?.substringAfter(":")
                        ?.trim()

                    if (location != null) {
                        try {
                            val url = URL(location)
                            url.host?.let { hosts.add(it) }
                        } catch (e: Exception) {
                            responsePacket.address.hostAddress?.let { hosts.add(it) }
                        }
                    } else {
                        responsePacket.address.hostAddress?.let { hosts.add(it) }
                    }
                } catch (e: java.net.SocketTimeoutException) {
                    break
                } catch (e: Exception) {
                }
            }
            socket.close()
        } catch (e: Exception) {
        }
        return hosts.toList()
    }

    private fun discoverSubnet(): List<String> {
        val localIp = getLocalIpv4Address() ?: return emptyList()
        val parts = localIp.split(".")
        if (parts.size != 4) return emptyList()
        val prefix = parts.take(3).joinToString(".")

        val hosts = mutableListOf<String>()
        val semaphore = Semaphore(12)

        for (hostNum in 1..254) {
            scope.launch {
                semaphore.acquire()
                try {
                    val candidate = "$prefix.$hostNum"
                    if (probeHost(candidate)) {
                        synchronized(hosts) { hosts.add(candidate) }
                    }
                } finally {
                    semaphore.release()
                }
            }
        }
        Thread.sleep(3000)
        return hosts
    }

    private fun probeHosts(channel: Channel<SamsungTV>, hosts: List<String>) {
        hosts.forEach { host ->
            scope.launch {
                if (probeHost(host)) {
                    try {
                        val url = URL("http://$host:8001/api/v2/")
                        val request = Request.Builder().url(url).build()
                        val response = okHttpClient.newCall(request).execute()
                        response.use { resp ->
                            if (resp.isSuccessful) {
                                val body = resp.body?.string() ?: return@use
                                val json = Json.decodeFromString<JsonObject>(body)
                                val device = json["device"] as? JsonObject ?: return@use
                                val name = (json["name"] as? JsonPrimitive)?.content
                                    ?.takeIf { it.isNotBlank() }
                                    ?? (device["modelName"] as? JsonPrimitive)?.content
                                    ?: "Samsung TV"
                                val tv = SamsungTV(id = host, name = name, host = host)
                                channel.trySend(tv)
                            }
                        }
                    } catch (e: Exception) {
                    }
                }
            }
        }
    }

    private fun probeHost(host: String): Boolean {
        try {
            val socket = java.net.Socket()
            socket.connect(InetSocketAddress(host, 8001), 250)
            socket.close()
            return true
        } catch (e: Exception) {
            return false
        }
    }

    private fun getLocalIpv4Address(): String? {
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces()
            while (interfaces.hasMoreElements()) {
                val networkInterface = interfaces.nextElement()
                if (networkInterface.name != "wlan0" && networkInterface.name != "eth0") continue

                val addresses = networkInterface.inetAddresses
                while (addresses.hasMoreElements()) {
                    val address = addresses.nextElement()
                    if (address is java.net.Inet4Address && !address.isLoopbackAddress) {
                        return address.hostAddress
                    }
                }
            }
        } catch (e: SocketException) {
        }
        return null
    }

    private fun createOkHttpClient(): OkHttpClient {
        val trustAllManager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<X509Certificate>?, authType: String?) {}
            override fun checkServerTrusted(chain: Array<X509Certificate>?, authType: String?) {}
            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }

        val sslContext = SSLContext.getInstance("TLS").apply {
            init(null, arrayOf<TrustManager>(trustAllManager), SecureRandom())
        }

        return OkHttpClient.Builder()
            .sslSocketFactory(sslContext.socketFactory, trustAllManager)
            .hostnameVerifier { _, _ -> true }
            .callTimeout(800, TimeUnit.MILLISECONDS)
            .build()
    }
}