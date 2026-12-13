package com.control4free.data.webrtc

import android.util.Log
import com.control4free.domain.model.ClientState
import com.control4free.domain.model.PadInfo
import com.control4free.domain.model.PadState
import com.control4free.domain.model.RPCError
import com.control4free.domain.repository.PS4Repository
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.channels.ClosedReceiveChannelException
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.MediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import org.webrtc.*
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.TimeUnit

// Use Java helper to avoid Kotlin deprecation error on MediaType.parse()
private val SDP_MEDIA_TYPE = MediaTypeHelper.createSdpMediaType()

/**
 * Android implementation of PS4 WebRTC client using Stream WebRTC.
 * Mirrors the iOS PS4Client.swift logic exactly.
 * PeerConnectionFactory is obtained lazily from WebRTCFactory on first connect.
 */
class PS4Client(
    private val json: Json = Json { ignoreUnknownKeys = true }
) : PS4Repository, PeerConnection.Observer, DataChannel.Observer {

    private val TAG = "PS4Client"

    // State flows
    private val _state = MutableStateFlow<ClientState>(ClientState.Idle)
    override val state = _state.asStateFlow()

    private val _pads = MutableStateFlow<List<PadInfo>>(emptyList())
    override val pads = _pads.asStateFlow()

    private val _rtt = MutableStateFlow<Int>(0)
    override val rtt = _rtt.asStateFlow()

    // Use channelFlow builder to convert Channel to Flow (consumeAsFlow not available in this kotlinx.coroutines version)
    private val _notice = Channel<String>(Channel.CONFLATED)
    override val notice: kotlinx.coroutines.flow.Flow<String> = channelFlow {
        try {
            while (true) {
                val item = _notice.receive()
                trySend(item)
            }
        } catch (e: ClosedReceiveChannelException) {
            // Channel closed, terminate flow
        }
    }

    private val _padLost = Channel<Unit>(Channel.CONFLATED)
    override val padLost: kotlinx.coroutines.flow.Flow<Unit> = channelFlow {
        try {
            while (true) {
                val item = _padLost.receive()
                trySend(item)
            }
        } catch (e: ClosedReceiveChannelException) {
            // Channel closed, terminate flow
        }
    }

    private val _rumble = Channel<PS4Repository.RumbleEvent>(Channel.CONFLATED)
    override val rumble: kotlinx.coroutines.flow.Flow<PS4Repository.RumbleEvent> = channelFlow {
        try {
            while (true) {
                val item = _rumble.receive()
                trySend(item)
            }
        } catch (e: ClosedReceiveChannelException) {
            // Channel closed, terminate flow
        }
    }

    // Connection state
    private var host = ""
    private var wantedPad: Int? = null
    private var everConnected = false
    private var didInitialGet = false
    private var ready = false
    private var latencyEnabled = false

    // WebRTC
    private var pc: PeerConnection? = null
    private var controlChannel: DataChannel? = null
    private var inputChannel: DataChannel? = null
    private var serial = 0

    // RPC
    private val nextId = AtomicInteger(0)
    private val pending = mutableMapOf<Int, CompletableDeferred<Any?>>()
    private var claimInFlight = false

    // Input
    private var desired = PadState()
    private var dirty = false
    private var inputSeq = 0
    private val history = mutableListOf<HistoryEntry>()
    private var lastButtons = 0
    private var lastSend = 0L
    private var lastRx = 0L
    private var lastProbe = 0L
    private var probeSeq = 0

    // Timers
    private var tickJob: Job? = null
    private var openTimeoutJob: Job? = null

    private data class HistoryEntry(val seq: Int, val buttons: Int)

    override suspend fun connect(host: String): Result<Unit> {
        this.host = host
        everConnected = false
        didInitialGet = false
        _pads.value = emptyList()
        wantedPad = null
        openPeer()
        return Result.success(Unit)
    }

    override suspend fun disconnect(): Result<Unit> {
        closePeer()
        everConnected = false
        didInitialGet = false
        wantedPad = null
        _pads.value = emptyList()
        _state.value = ClientState.Idle
        return Result.success(Unit)
    }

    // Shared OkHttp client for HTTP requests
    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(6, TimeUnit.SECONDS)
        .writeTimeout(6, TimeUnit.SECONDS)
        .build()

    override suspend fun testConnection(host: String): Result<String> = coroutineScope {
        val urlString = "http://$host/"
        val request = Request.Builder()
            .url(urlString)
            .header("User-Agent", "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36")
            .header("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
            .get()
            .build()
        try {
            val response = httpClient.newCall(request).execute()
            val body = response.body?.string() ?: ""
            val version = extractVersion(body) ?: "OK"
            Result.success("PS4 доступна (v$version)")
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    private fun extractVersion(html: String): String? {
        val idx = html.indexOf("Control4Free")
        if (idx >= 0) {
            val after = html.substring(idx + "Control4Free".length)
            val regex = "\\d+(\\.\\d+)+".toRegex()
            return regex.find(after)?.value
        }
        return null
    }

    override suspend fun claimPad(padIndex: Int): Result<Unit> {
        wantedPad = padIndex
        claimInFlight = true
        return request("claim", listOf(padIndex)).map { result ->
            handleStatus(result)
            claimInFlight = false
        }.onFailure { e ->
            claimInFlight = false
            if (e is RPCError && (e.code == 409 || e.code == 503)) {
                wantedPad = null
            }
        }
    }

    override suspend fun leavePad(padIndex: Int): Result<Unit> {
        if (wantedPad == padIndex) wantedPad = null
        return request("leave", listOf(padIndex)).map { handleStatus(it) }
    }

    override fun setInput(state: PadState) {
        val buttonsChanged = state.buttons != desired.buttons
        desired = state
        dirty = true
        if (buttonsChanged) flush()
    }

    // MARK: - Connection

    private fun openPeer() {
        closePeer()
        _state.value = when {
            everConnected -> ClientState.Reconnecting
            else -> ClientState.Connecting
        }

        // Lazy WebRTC init: PeerConnectionFactory created only on first connect
        val factory = WebRTCFactory.get()

        // Stream WebRTC: RTCConfiguration - try constructor with iceServers
        val config = PeerConnection.RTCConfiguration(emptyList())
        val constraints = MediaConstraints()
        pc = factory.createPeerConnection(config, constraints, this)
        if (pc == null) {
            fail("Не удалось создать WebRTC-соединение")
            return
        }

        // Stream WebRTC DataChannel.Init - no-arg constructor, set properties individually
        val controlConfig = DataChannel.Init()
        controlConfig.negotiated = true
        controlConfig.id = 0
        controlConfig.ordered = true
        val inputConfig = DataChannel.Init()
        inputConfig.negotiated = true
        inputConfig.id = 1
        inputConfig.ordered = false
        inputConfig.maxRetransmits = 0

        controlChannel = pc?.createDataChannel("control", controlConfig)
        inputChannel = pc?.createDataChannel("input", inputConfig)

        controlChannel?.registerObserver(this)
        inputChannel?.registerObserver(this)

        val currentSerial = serial

        openTimeoutJob = CoroutineScope(Dispatchers.IO).launch {
            delay(10000)
            if (serial == currentSerial) {
                fail("PS4 не отвечает по UDP 4264. Проверьте сеть (гостевая сеть и изоляция клиентов мешают).")
            }
        }

        pc?.createOffer(object : SdpObserver {
            override fun onCreateSuccess(sessionDescription: SessionDescription) {
                pc?.setLocalDescription(object : SdpObserver {
                    override fun onSetSuccess() {
                        postOffer(pc?.localDescription?.description ?: sessionDescription.description, currentSerial)
                    }
                    override fun onSetFailure(error: String) {
                        if (serial == currentSerial) fail(error)
                    }
                    override fun onCreateSuccess(s: SessionDescription) {}
                    override fun onCreateFailure(error: String) {}
                })
            }
            override fun onCreateFailure(error: String) {
                if (serial == currentSerial) fail(error)
            }
            override fun onSetSuccess() {}
            override fun onSetFailure(error: String) {}
        }, constraints)
    }

    private fun postOffer(offer: String, id: Int) {
        if (!didInitialGet) {
            didInitialGet = true
            doInitialGetThenPost(offer, id)
            return
        }
        sendPostRequest(offer, id)
    }

    private fun doInitialGetThenPost(offer: String, id: Int) {
        val getUrl = "http://$host/"
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val request = Request.Builder()
                    .url(getUrl)
                    .header("User-Agent", "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36")
                    .header("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
                    .get()
                    .build()
                httpClient.newCall(request).execute().use { /* ignore response body */ }
                sendPostRequest(offer, id)
            } catch (e: Exception) {
                if (serial == id) fail(e.message ?: "Initial GET failed")
            }
        }
    }

    private fun sendPostRequest(offer: String, id: Int) {
        val postUrl = "http://$host/rtc"
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val requestBody = RequestBody.create(SDP_MEDIA_TYPE, offer)
                val request = Request.Builder()
                    .url(postUrl)
                    .header("Origin", "http://$host")
                    .header("Referer", "http://$host/")
                    .header("User-Agent", "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36")
                    .post(requestBody)
                    .build()
                val response = httpClient.newCall(request).execute()
                val responseBody = response.body?.string() ?: ""
                response.close()
                if (serial != id) return@launch

                pc?.setRemoteDescription(object : SdpObserver {
                    override fun onSetSuccess() {}
                    override fun onSetFailure(error: String) {
                        if (serial == id) fail(error)
                    }
                    override fun onCreateSuccess(s: SessionDescription) {}
                    override fun onCreateFailure(error: String) {}
                }, SessionDescription(SessionDescription.Type.ANSWER, responseBody))
            } catch (e: Exception) {
                if (serial == id) fail(e.message ?: "POST failed")
            }
        }
    }

    private fun fail(message: String) {
        if (serial != serial) return  // stale
        closePeer()
        if (everConnected) {
            didInitialGet = false
            _state.value = ClientState.Reconnecting
            CoroutineScope(Dispatchers.IO).launch {
                delay(1500)
                if (serial == this@PS4Client.serial) openPeer()
            }
        } else {
            _state.value = ClientState.Failed(message)
        }
    }

    private fun closePeer() {
        serial++
        openTimeoutJob?.cancel()
        tickJob?.cancel()
        controlChannel?.unregisterObserver()
        inputChannel?.unregisterObserver()
        pc?.dispose()
        pc = null
        controlChannel = null
        inputChannel = null
        ready = false
        claimInFlight = false
        pending.clear()
    }

    private fun peerReady() {
        if (ready) return
        ready = true
        everConnected = true
        openTimeoutJob?.cancel()
        lastRx = System.currentTimeMillis()
        lastSend = 0
        lastProbe = 0
        inputSeq = 0
        history.clear()
        lastButtons = 0
        dirty = true
        _state.value = ClientState.Connected

        // Launch coroutine for suspend calls
        CoroutineScope(Dispatchers.IO).launch {
            request("info", emptyList()).onSuccess { result ->
                if (result is Map<*, *>) {
                    latencyEnabled = (result["latency"] as? Boolean) ?: false
                }
            }

            if (wantedPad != null) claimPad(wantedPad!!)
        }

        tickJob = CoroutineScope(Dispatchers.Default).launch {
            while (isActive) {
                delay(8) // ~125 Hz
                tick()
            }
        }
    }

    // MARK: - Sending

    private fun jsonRpc(id: Int?, method: String, params: List<Int>): String {
        val map = mutableMapOf<String, Any>(
            "method" to method,
            "params" to params
        )
        id?.let { map["id"] = it }
        return json.encodeToString(map)
    }

    private fun send(text: String, channel: DataChannel?) {
        if (channel?.state() == DataChannel.State.OPEN) {
            // Stream WebRTC DataChannel uses send(Buffer)
            val buffer = DataChannel.Buffer(ByteBuffer.wrap(text.toByteArray()), false)
            channel.send(buffer)
        }
    }

    private suspend fun request(method: String, params: List<Int>): Result<Any?> {
        if (controlChannel?.state() != DataChannel.State.OPEN) {
            return Result.failure(Exception("Not connected"))
        }
        val id = nextId.incrementAndGet()
        val deferred = CompletableDeferred<Any?>()
        pending[id] = deferred
        send(jsonRpc(id, method, params), controlChannel)
        return try {
            Result.success(deferred.await())
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    private fun flush() {
        if (!ready || wantedPad == null) return
        if (inputChannel?.state() != DataChannel.State.OPEN) return

        inputSeq++
        val s = desired
        val params = mutableListOf<Int>(
            wantedPad!!, inputSeq, s.buttons, s.lx, s.ly, s.rx, s.ry, s.l2, s.r2, s.touches.size
        )
        for (t in s.touches) {
            params.addAll(listOf(t.id, t.x, t.y))
        }
        val recent = history.filter { it.seq < inputSeq }.takeLast(4)
        params.add(recent.size)
        for (h in recent) {
            params.addAll(listOf(h.seq, h.buttons))
        }
        send(jsonRpc(null, "i", params), inputChannel)

        if (s.buttons != lastButtons) {
            history.add(HistoryEntry(inputSeq, s.buttons))
            if (history.size > 4) history.removeFirst()
            lastButtons = s.buttons
        }
        lastSend = System.currentTimeMillis()
        dirty = false
    }

    private fun tick() {
        val t = System.currentTimeMillis()
        if (dirty) {
            flush()
        } else if (wantedPad != null && t - lastSend >= 1000) {
            flush()
        }
        if (t - lastProbe >= 2000) {
            lastProbe = t
            probeSeq++
            send(jsonRpc(null, "e", listOf(probeSeq, t.toInt())), inputChannel)
        }
        if (t - lastRx > 4000) {
            fail("Связь с PS4 потеряна")
        }
    }

    // MARK: - Receiving

    private fun handle(text: String) {
        lastRx = System.currentTimeMillis()
        val obj = try {
            json.decodeFromString<Map<String, Any>>(text)
        } catch (e: Exception) {
            return
        }

        // Response to RPC
        if (obj.containsKey("id")) {
            val id = (obj["id"] as? Number)?.toInt() ?: return
            val deferred = pending.remove(id)
            if (obj.containsKey("result")) {
                deferred?.complete(obj["result"])
            } else if (obj["error"] is Map<*, *>) {
                val e = obj["error"] as Map<String, Any>
                deferred?.completeExceptionally(Exception(
                    "RPC Error ${(e["code"] as? Number)?.toInt() ?: 0}: ${(e["message"] as? String) ?: ""}"
                ))
            } else {
                deferred?.complete(null)
            }
            return
        }

        // Notification
        val method = obj["method"] as? String ?: return
        when (method) {
            "s" -> obj["params"]?.let { handleStatus(it) }
            "v" -> {
                val p = (obj["params"] as? List<*>)?.map { it as Int }
                if (p != null && p.size >= 3) {
                    _rumble.trySend(PS4Repository.RumbleEvent(p[0], p[1], p[2]))
                }
            }
            "e" -> {
                val p = (obj["params"] as? List<*>)?.map { it as Int }
                if (p != null && p.size >= 2) {
                    val rttMs = maxOf(0, (System.currentTimeMillis() - p[1]).toInt())
                    _rtt.value = rttMs
                    if (latencyEnabled) {
                        send(jsonRpc(null, "latency", listOf(p[0], minOf(rttMs, 60000))), inputChannel)
                    }
                }
            }
            "error" -> {
                val p = obj["params"] as? Map<String, Any>
                p?.get("message")?.let { _notice.trySend(it.toString()) }
            }
        }
    }

    private fun handleStatus(value: Any?) {
        val status = value as? Map<String, Any> ?: return
        val list = status["pads"] as? List<Any> ?: return
        val pads = list.mapNotNull { item ->
            (item as? Map<String, Any>)?.let { p ->
                PadInfo(
                    pad = (p["pad"] as? Number)?.toInt() ?: 0,
                    name = (p["name"] as? String) ?: "",
                    user = (p["user"] as? String) ?: "",
                    state = (p["state"] as? String) ?: "",
                    mine = (p["mine"] as? Boolean) ?: false,
                    clients = (p["clients"] as? Number)?.toInt() ?: 0,
                    color = (p["color"] as? List<*>)?.map { it as Int } ?: listOf(255, 255, 255)
                )
            }
        }
        _pads.value = pads

        // Check if our pad was freed
        if (wantedPad != null && !claimInFlight) {
            val info = pads.firstOrNull { it.pad == wantedPad }
            if (info != null && !info.mine && info.state == "free") {
                wantedPad = null
                _padLost.trySend(Unit)
            }
        }
    }

    // MARK: - DataChannel.Observer (Stream WebRTC API)

    // Stream WebRTC DataChannel.Observer.onStateChange has no parameters
    override fun onStateChange() {
        // Check state of both channels (state() is a function in Stream WebRTC)
        if (controlChannel?.state() == DataChannel.State.OPEN &&
            inputChannel?.state() == DataChannel.State.OPEN) {
            peerReady()
        } else if (controlChannel?.state() == DataChannel.State.CLOSED ||
                   inputChannel?.state() == DataChannel.State.CLOSED) {
            fail("Соединение закрыто")
        }
    }

    // Stream WebRTC DataChannel.Observer.onMessage signature (matches Google WebRTC)
    override fun onMessage(buffer: org.webrtc.DataChannel.Buffer) {
        val text = String(buffer.data.array())
        handle(text)
    }

    // Required by DataChannel.Observer interface
    override fun onBufferedAmountChange(previousAmount: Long) {
        // Not used but required by interface
    }

    // MARK: - PeerConnection.Observer (stubs)

    override fun onSignalingChange(state: PeerConnection.SignalingState) {}
    override fun onIceConnectionChange(state: PeerConnection.IceConnectionState) {
        if (state == PeerConnection.IceConnectionState.FAILED ||
            state == PeerConnection.IceConnectionState.CLOSED) {
            fail("Соединение с PS4 прервано")
        }
    }
    override fun onIceConnectionReceivingChange(receiving: Boolean) {}
    override fun onIceGatheringChange(state: PeerConnection.IceGatheringState) {}
    override fun onIceCandidate(candidate: IceCandidate) {}
    override fun onIceCandidatesRemoved(candidates: Array<IceCandidate>) {}
    override fun onAddStream(stream: MediaStream) {}
    override fun onRemoveStream(stream: MediaStream) {}
    override fun onDataChannel(channel: DataChannel) {}
    override fun onRenegotiationNeeded() {}
    override fun onAddTrack(receiver: RtpReceiver, streams: Array<MediaStream>) {}
}