package com.shipitandrei.remotetvplus.network

import android.content.Context
import android.util.Base64
import com.shipitandrei.remotetvplus.model.RemoteCommand
import com.shipitandrei.remotetvplus.model.SamsungTV
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.SecureRandom
import java.security.cert.X509Certificate
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

class SamsungTVClient(
    private val context: Context,
    private val scope: CoroutineScope,
    var onStateChange: (ConnectionState) -> Unit,
    var onMessage: (String) -> Unit
) {

    private var webSocket: WebSocket? = null
    private var currentTV: SamsungTV? = null
    var authToken: String? = null
    private val pendingCommands = Channel<String>(Channel.UNLIMITED)
    private val client = createOkHttpClient()

    sealed interface ConnectionState {
        data class Connected(val tv: SamsungTV) : ConnectionState
        data class Connecting(val tv: SamsungTV) : ConnectionState
        data class WaitingForApproval(val tv: SamsungTV) : ConnectionState
        data class Disconnected(val error: String?) : ConnectionState
        object Idle : ConnectionState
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
            .build()
    }

    fun connect(tv: SamsungTV, token: String?) {
        currentTV = tv
        authToken = token
        scope.launch {
            onStateChange(ConnectionState.Connecting(tv))
            val url = buildWebSocketUrl(tv, token)
            val request = Request.Builder().url(url).build()
            webSocket = client.newWebSocket(request, WebSocketListenerImpl())
        }
    }

    private fun buildWebSocketUrl(tv: SamsungTV, token: String?): URL {
        val baseUrl = "wss://${tv.host}:8002/api/v2/channels/samsung.remote.control"
        val nameParam = Base64.encodeToString("Samsung Remote".toByteArray(StandardCharsets.UTF_8), Base64.NO_WRAP)
        val urlString = if (token != null && token.isNotBlank()) {
            "$baseUrl?name=$nameParam&token=$token"
        } else {
            "$baseUrl?name=$nameParam"
        }
        return URL(urlString)
    }

    fun sendCommand(command: RemoteCommand, action: String = "Click") {
        val message = buildCommandMessage(command, action)
        sendMessage(message)
    }

    fun beginCommand(command: RemoteCommand) {
        sendCommand(command, "Press")
    }

    fun endCommand(command: RemoteCommand) {
        sendCommand(command, "Release")
    }

    fun moveCursor(dx: Int, dy: Int) {
        val timestampMs = System.currentTimeMillis()
        val message = """{
            "method": "ms.remote.control",
            "params": {
                "Cmd": "Move",
                "Position": {"x": $dx, "y": $dy, "Time": $timestampMs},
                "TypeOfRemote": "ProcessMouseDevice"
            }
        }""".trimIndent()
        sendMessage(message)
    }

    fun mouseClick(right: Boolean = false) {
        val cmd = if (right) "RightClick" else "LeftClick"
        val message = """{
            "method": "ms.remote.control",
            "params": {
                "Cmd": "$cmd",
                "TypeOfRemote": "ProcessMouseDevice"
            }
        }""".trimIndent()
        sendMessage(message)
    }

    fun scrollWheel(dx: Int, dy: Int) {
        val message = """{
            "method": "ms.remote.control",
            "params": {
                "Cmd": "Wheel",
                "Position": {"x": $dx, "y": $dy},
                "TypeOfRemote": "ProcessMouseDevice"
            }
        }""".trimIndent()
        sendMessage(message)
    }

    fun sendText(text: String) {
        val encoded = Base64.encodeToString(text.toByteArray(StandardCharsets.UTF_8), Base64.NO_WRAP)
        val message = """{
            "method": "ms.remote.control",
            "params": {
                "Cmd": "$encoded",
                "DataOfCmd": "base64",
                "TypeOfRemote": "SendInputString"
            }
        }""".trimIndent()
        sendMessage(message)
    }

    fun endTextInput() {
        val message = """{"method": "ms.remote.control", "params": {"TypeOfRemote": "SendInputEnd"}}"""
        sendMessage(message)
    }

    private fun buildCommandMessage(command: RemoteCommand, action: String): String {
        return """{
            "method": "ms.remote.control",
            "params": {
                "Cmd": "$action",
                "DataOfCmd": "${command.samsungKey}",
                "Option": "false",
                "TypeOfRemote": "SendRemoteKey"
            }
        }""".trimIndent()
    }

    private fun sendMessage(message: String) {
        scope.launch {
            webSocket?.send(message) ?: pendingCommands.send(message)
        }
    }

    fun disconnect() {
        webSocket?.cancel()
        webSocket = null
        currentTV = null
        onStateChange(ConnectionState.Disconnected(null))
    }

    inner class WebSocketListenerImpl : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: okhttp3.Response) {
            scope.launch {
                onStateChange(ConnectionState.WaitingForApproval(currentTV!!))
                for (msg in pendingCommands) {
                    webSocket.send(msg)
                }
            }
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            scope.launch {
                onMessage(text)
                handleServerMessage(text)
            }
        }

        override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
            scope.launch {
                val text = bytes.utf8()
                onMessage(text)
                handleServerMessage(text)
            }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            webSocket.close(1000, null)
            scope.launch {
                onStateChange(ConnectionState.Disconnected("Closed by server: $reason"))
            }
        }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: okhttp3.Response?) {
            scope.launch {
                onStateChange(ConnectionState.Disconnected(t.message))
            }
        }

        private fun handleServerMessage(text: String) {
            try {
                val json = Json.decodeFromString<JsonObject>(text)
                val event = json["event"]?.jsonPrimitive?.content
                when (event) {
                    "ms.channel.connect" -> {
                        val token = extractToken(json)
                        if (token != null) {
                            authToken = token
                        }
                        currentTV?.let { onStateChange(ConnectionState.Connected(it)) }
                    }
                    "ms.channel.unauthorized", "ms.channel.timeOut" -> {
                        onStateChange(ConnectionState.Disconnected("Unauthorized or timeout"))
                    }
                }
            } catch (e: Exception) {
            }
        }

        private fun extractToken(json: JsonObject): String? {
            if (json.containsKey("token")) {
                return json["token"]?.jsonPrimitive?.content
            }
            if (json.containsKey("data")) {
                val data = json["data"]
                if (data is JsonPrimitive) {
                    val nested = Json.decodeFromString<JsonObject>(data.content)
                    return extractToken(nested)
                } else if (data is JsonObject) {
                    return extractToken(data)
                }
            }
            return null
        }
    }
}