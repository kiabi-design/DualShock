package com.control4free.controller

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONObject
import org.webrtc.DataChannel
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.MediaStream
import org.webrtc.PeerConnection
import org.webrtc.PeerConnectionFactory
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.TimeUnit

data class PadInfo(
    val pad: Int,
    val name: String,
    val user: String,
    val state: String, // free, connecting, select, ready, paused, error
    val mine: Boolean,
    val clients: Int,
    val color: List<Int>,
    val light: List<Int>? = null, // real brightness; null with an older PKG or before the bar is lit
)

data class RPCError(val code: Int, val message: String)

private open class SimpleSdpObserver : SdpObserver {
    override fun onCreateSuccess(desc: SessionDescription) {}
    override fun onSetSuccess() {}
    override fun onCreateFailure(error: String?) {}
    override fun onSetFailure(error: String?) {}
}

/**
 * Talks to the Control4Free service on the PS4 exactly like the web page does (docs/protocol.md):
 * POST an SDP offer to /rtc, then use two negotiated data channels, `control` (id 0, reliable)
 * and `input` (id 1, unordered, no retransmits). Everything here runs on the main thread.
 */
class PS4Client(context: Context) {
    sealed interface State {
        data object Idle : State
        data object Connecting : State
        data object Connected : State
        data object Reconnecting : State
        data class Failed(val message: String) : State
    }

    // Callbacks, set by whichever screen is showing.
    var onState: ((State) -> Unit)? = null
    var onStatus: ((List<PadInfo>) -> Unit)? = null
    var onRumble: ((pad: Int, large: Int, small: Int) -> Unit)? = null
    var onRTT: ((Int) -> Unit)? = null
    var onNotice: ((String) -> Unit)? = null
    var onPadLost: (() -> Unit)? = null

    var state: State = State.Idle
        private set
    var host: String = ""
        private set
    var pads: List<PadInfo> = emptyList()
        private set

    /** The controller this device wants. Re-claimed automatically after a reconnect. */
    var wantedPad: Int? = null
        private set

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())

    private val cookies = HashMap<String, MutableMap<String, Cookie>>()
    private val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(6, TimeUnit.SECONDS)
        .readTimeout(6, TimeUnit.SECONDS)
        .writeTimeout(6, TimeUnit.SECONDS)
        .cookieJar(object : CookieJar {
            override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
                synchronized(this@PS4Client.cookies) {
                    val jar = this@PS4Client.cookies.getOrPut(url.host) { HashMap() }
                    for (c in cookies) jar[c.name] = c
                }
            }

            override fun loadForRequest(url: HttpUrl): List<Cookie> =
                synchronized(this@PS4Client.cookies) { this@PS4Client.cookies[url.host]?.values?.toList() ?: emptyList() }
        })
        .build()

    private var pc: PeerConnection? = null
    private var control: DataChannel? = null
    private var input: DataChannel? = null

    /** Bumped whenever a peer is created or torn down; stale callbacks compare against it. */
    private var serial = 0
    private var everConnected = false
    private var ready = false
    private var openTimeout: Runnable? = null
    private var ticking = false

    private var nextId = 0
    private val pending = HashMap<Int, (Any?, RPCError?) -> Unit>()
    private var claimInFlight = false
    private var latencyEnabled = false

    // Input state
    private var desired = PadState()
    private var resends = 0
    private var dirty = false
    private var inputSeq = 0
    private val history = ArrayList<Pair<Int, Int>>() // (seq, buttons)
    private var lastButtons = 0
    private var lastSend = 0.0
    private var lastRx = 0.0
    private var lastProbe = 0.0
    private var lastTick = 0.0
    private var rttSmoothed = 0.0
    private var probeSeq = 0
    /** Consecutive failed attempts since the last good connection (drives the reconnect back-off). */
    private var reconnectAttempts = 0
    /** Tries made to get our controller back after a reconnect. */
    private var reclaimAttempts = 0

    private val epoch = SystemClock.elapsedRealtimeNanos()

    /** Seconds since the client was created (small numbers keep the probe timestamps inside an Int). */
    private val now: Double get() = (SystemClock.elapsedRealtimeNanos() - epoch) / 1e9 + 1.0

    /** Tracks whether we've done the initial GET to establish the session. */
    private var didInitialGet = false

    private val tickRunnable = object : Runnable {
        override fun run() {
            if (!ticking) return
            tick()
            if (ticking) main.postDelayed(this, 8)
        }
    }

    // MARK: - Public API

    fun clearHandlers() {
        onState = null; onStatus = null; onRumble = null; onRTT = null; onNotice = null; onPadLost = null
    }

    fun connect(host: String) {
        this.host = host
        everConnected = false
        didInitialGet = false
        pads = emptyList()
        wantedPad = null
        openPeer()
    }

    fun disconnect() {
        closePeer()
        everConnected = false
        didInitialGet = false
        wantedPad = null
        pads = emptyList()
        setState(State.Idle)
    }

    /** Ask for one controller (0...3). The answer can take up to ~18 s while the PS4 creates it. */
    fun claim(pad: Int, completion: ((String?) -> Unit)? = null) {
        wantedPad = pad
        claimInFlight = true
        request("claim", listOf(pad)) { result, error ->
            claimInFlight = false
            if (result != null) {
                handleStatus(result)
                completion?.invoke(null)
            } else {
                if (error?.code == 409 || error?.code == 503) wantedPad = null
                val message = error?.message
                completion?.invoke(if (message.isNullOrEmpty()) tr("Не удалось занять контроллер", "Couldn't claim the controller") else message)
            }
        }
    }

    /**
     * After a reconnect the PS4 may still hold the controller for our previous (dead) connection and answer
     * 409/503 for a few seconds. Giving up on the first answer would silently stop all input while the screen
     * still says "connected", so the claim is retried for ~12 s before the controller is reported as lost.
     */
    private fun reclaimWantedPad() {
        val pad = wantedPad ?: return
        reclaimAttempts = 0
        claimInFlight = true // stays true for the whole retry period: status updates must not drop the pad meanwhile
        attemptReclaim(pad, serial)
    }

    private fun attemptReclaim(pad: Int, token: Int) {
        if (token != serial || wantedPad != pad) { claimInFlight = false; return }
        request("claim", listOf(pad)) { result, _ ->
            if (token != serial || wantedPad != pad) return@request
            if (result != null) {
                claimInFlight = false
                reclaimAttempts = 0
                handleStatus(result)
                return@request
            }
            if (reclaimAttempts < 12) {
                reclaimAttempts += 1
                main.postDelayed({ attemptReclaim(pad, token) }, 1000)
            } else {
                claimInFlight = false
                wantedPad = null
                onPadLost?.invoke()
            }
        }
    }

    fun leave(pad: Int) {
        if (wantedPad == pad) wantedPad = null
        request("leave", listOf(pad)) { result, _ ->
            if (result != null) handleStatus(result)
        }
    }

    /**
     * Test if the PS4's HTTP server is reachable and responding.
     * Calls completion with (true, versionString) on success, (false, errorMessage) on failure.
     */
    fun testConnection(host: String, completion: (Boolean, String) -> Unit) {
        val request = try {
            Request.Builder().url("http://$host/").get().build()
        } catch (e: IllegalArgumentException) {
            completion(false, "Invalid URL")
            return
        }
        val client = http.newBuilder().callTimeout(5, TimeUnit.SECONDS).build()
        client.newCall(request).enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                main.post {
                    val text = e.localizedMessage ?: e.toString()
                    completion(false, tr("Сеть: $text", "Network: $text"))
                }
            }

            override fun onResponse(call: Call, response: Response) {
                val code = response.code
                val text = try { response.body?.string() } catch (e: IOException) { null }
                response.close()
                main.post {
                    if (code == 200 && text != null) {
                        // Try to extract version from the HTML page
                        var version = "OK"
                        val m = Regex("Control4Free").find(text)
                        if (m != null) {
                            val after = text.substring(m.range.last + 1)
                            val v = Regex("[\\d.]{3,}").find(after)
                            if (v != null) version = "v" + v.value
                        }
                        completion(true, tr("PS4 доступна ($version)", "PS4 reachable ($version)"))
                    } else {
                        completion(false, tr("PS4 ответила кодом $code", "PS4 replied with code $code"))
                    }
                }
            }
        })
    }

    /** Latest controller state from the screen. Button changes go out immediately, analog changes at up to ~120 Hz. */
    fun setInput(state: PadState) {
        val buttonsChanged = state.buttons != desired.buttons || state.l2 != desired.l2 || state.r2 != desired.r2
        desired = state.copy()
        dirty = true
        if (buttonsChanged) {
            flush()
            // The input channel is unreliable: a lost "pressed" or "released" packet would leave a button stuck
            // (one tap = many shots, R2 only working after another button). So the new state is repeated a few times.
            resends = 4
        }
    }

    // MARK: - Connection

    private fun setState(new: State) {
        state = new
        onState?.invoke(new)
    }

    private fun openPeer() {
        closePeer()
        setState(if (everConnected) State.Reconnecting else State.Connecting)

        val factory = factory(appContext)
        val config = PeerConnection.RTCConfiguration(emptyList()).apply {
            sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
        }
        // PS4 uses ICE-lite: it provides its host candidate in the answer. No STUN / TURN servers (protocol.md).

        val token = serial
        val observer = object : PeerConnection.Observer {
            override fun onSignalingChange(newState: PeerConnection.SignalingState?) {}
            override fun onIceConnectionChange(newState: PeerConnection.IceConnectionState?) {
                if (newState != PeerConnection.IceConnectionState.FAILED && newState != PeerConnection.IceConnectionState.CLOSED) return
                main.post {
                    if (token != serial) return@post
                    fail(serial, tr("Соединение с PS4 прервано", "The connection to the PS4 dropped"))
                }
            }
            override fun onIceConnectionReceivingChange(receiving: Boolean) {}
            override fun onIceGatheringChange(newState: PeerConnection.IceGatheringState?) {}
            override fun onIceCandidate(candidate: IceCandidate?) {}
            override fun onIceCandidatesRemoved(candidates: Array<out IceCandidate>?) {}
            override fun onAddStream(stream: MediaStream?) {}
            override fun onRemoveStream(stream: MediaStream?) {}
            override fun onDataChannel(dataChannel: DataChannel?) {}
            override fun onRenegotiationNeeded() {}
        }

        val peer = factory.createPeerConnection(config, observer)
        if (peer == null) {
            fail(serial, tr("Не удалось создать WebRTC-соединение", "Couldn't create the WebRTC connection"))
            return
        }
        val controlInit = DataChannel.Init().apply {
            negotiated = true
            this.id = 0
            ordered = true
        }
        val inputInit = DataChannel.Init().apply {
            negotiated = true
            this.id = 1
            ordered = false
            maxRetransmits = 0
        }
        val controlChannel = peer.createDataChannel("control", controlInit)
        val inputChannel = peer.createDataChannel("input", inputInit)
        if (controlChannel == null || inputChannel == null) {
            controlChannel?.dispose()
            inputChannel?.dispose()
            peer.close()
            peer.dispose()
            fail(serial, tr("Не удалось создать каналы данных", "Couldn't create the data channels"))
            return
        }
        controlChannel.registerObserver(ChannelObserver(controlChannel))
        inputChannel.registerObserver(ChannelObserver(inputChannel))
        pc = peer
        control = controlChannel
        input = inputChannel

        val timeout = Runnable {
            fail(token, tr("PS4 не отвечает по UDP 4264. Проверьте сеть (гостевая сеть и изоляция клиентов мешают).",
                "The PS4 isn't answering on UDP 4264. Check the network (guest Wi-Fi and client isolation block it)."))
        }
        openTimeout = timeout
        main.postDelayed(timeout, 10_000)

        peer.createOffer(object : SimpleSdpObserver() {
            override fun onCreateSuccess(desc: SessionDescription) {
                main.post {
                    if (token != serial) return@post
                    peer.setLocalDescription(object : SimpleSdpObserver() {
                        override fun onSetSuccess() {
                            main.post {
                                if (token != serial) return@post
                                val sdp = peer.localDescription?.description ?: desc.description
                                post(sdp, token)
                            }
                        }

                        override fun onSetFailure(error: String?) {
                            main.post { fail(token, error ?: "setLocalDescription") }
                        }
                    }, desc)
                }
            }

            override fun onCreateFailure(error: String?) {
                main.post { fail(token, error ?: "offer") }
            }
        }, MediaConstraints())
    }

    private fun post(offer: String, token: Int) {
        // If we haven't done the initial GET yet, do it first to establish cookies/session like a browser
        if (!didInitialGet) {
            didInitialGet = true
            doInitialGetThenPost(offer, token)
            return
        }
        sendPostRequest(offer, token)
    }

    private fun doInitialGetThenPost(offer: String, token: Int) {
        val request = try {
            Request.Builder()
                .url("http://$host/")
                .get()
                // Browser-like headers for the initial page load
                .header("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
                .header("User-Agent", USER_AGENT)
                .header("Connection", "keep-alive")
                .header("Sec-Fetch-Dest", "document")
                .header("Sec-Fetch-Mode", "navigate")
                .header("Sec-Fetch-Site", "none")
                .header("Sec-Fetch-User", "?1")
                .build()
        } catch (e: IllegalArgumentException) {
            fail(token, "URL")
            return
        }
        http.newCall(request).enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                main.post {
                    if (token != serial) return@post
                    fail(token, e.localizedMessage ?: e.toString())
                }
            }

            override fun onResponse(call: Call, response: Response) {
                response.close()
                main.post {
                    if (token != serial) return@post
                    // Initial GET done, now send the POST with the SDP offer
                    sendPostRequest(offer, token)
                }
            }
        })
    }

    private fun sendPostRequest(offer: String, token: Int) {
        val origin = "http://$host"
        val body = offer.toByteArray(Charsets.UTF_8).toRequestBody("application/sdp".toMediaType())
        val request = try {
            Request.Builder()
                .url("$origin/rtc")
                .post(body)
                .header("Origin", origin)
                .header("Referer", "$origin/")
                .header("User-Agent", USER_AGENT)
                .header("Accept", "*/*")
                .header("Connection", "keep-alive")
                .header("Sec-Fetch-Dest", "empty")
                .header("Sec-Fetch-Mode", "cors")
                .header("Sec-Fetch-Site", "same-origin")
                .build()
        } catch (e: IllegalArgumentException) {
            fail(token, "URL")
            return
        }
        http.newCall(request).enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                main.post {
                    if (token != serial) return@post
                    fail(token, e.localizedMessage ?: tr("Нет ответа от PS4", "No answer from the PS4"))
                }
            }

            override fun onResponse(call: Call, response: Response) {
                val code = response.code
                val answer = try { response.body?.string() } catch (e: IOException) { null }
                response.close()
                main.post {
                    if (token != serial) return@post
                    if (code != 200 || answer == null) {
                        fail(token, httpMessage(code))
                        return@post
                    }
                    val peer = pc ?: return@post
                    peer.setRemoteDescription(object : SimpleSdpObserver() {
                        override fun onSetFailure(error: String?) {
                            main.post { if (token == serial) fail(token, error ?: "setRemoteDescription") }
                        }
                    }, SessionDescription(SessionDescription.Type.ANSWER, answer))
                }
            }
        })
    }

    private fun httpMessage(code: Int): String = when (code) {
        503 -> tr("Служба на PS4 занята или недоступна (503)", "The PS4 service is busy or unavailable (503)")
        403 -> tr("PS4 отклонила подключение (403)", "The PS4 refused the connection (403)")
        404 -> tr("Эндпоинт /rtc не найден (404). Убедитесь, что Control4Free запущен на PS4 (в GoldHEN) и это актуальная версия с поддержкой WebRTC.",
            "Endpoint /rtc not found (404). Make sure Control4Free is running on PS4 (in GoldHEN) and it's a recent version with WebRTC support.")
        else -> tr("PS4 ответила кодом $code", "The PS4 answered with code $code")
    }

    /** One attempt is over. Before the first success this reports the error; afterwards it retries until `disconnect()`. */
    private fun fail(token: Int, message: String) {
        if (token != serial) return
        closePeer()
        if (everConnected) {
            didInitialGet = false // Re-establish session on reconnect
            setState(State.Reconnecting)
            val retryToken = serial
            // 1.5 s, 2 s, 2.5 s ... up to 5 s: quick recovery from a blip, no hammering when the PS4 is gone.
            val delay = minOf(5000L, 1500L + 500L * reconnectAttempts)
            reconnectAttempts += 1
            main.postDelayed({
                if (retryToken != serial) return@postDelayed
                openPeer()
            }, delay)
        } else {
            setState(State.Failed(message))
        }
    }

    private fun closePeer() {
        serial += 1
        openTimeout?.let { main.removeCallbacks(it) }
        openTimeout = null
        ticking = false
        main.removeCallbacks(tickRunnable)
        try {
            control?.unregisterObserver()
            input?.unregisterObserver()
            control?.close()
            input?.close()
            control?.dispose()
            input?.dispose()
            pc?.close()
            pc?.dispose()
        } catch (e: Exception) {
            // The native objects may already be gone; nothing to do.
        }
        pc = null
        control = null
        input = null
        ready = false
        claimInFlight = false
        pending.clear()
    }

    private fun peerReady() {
        if (ready) return
        ready = true
        everConnected = true
        reconnectAttempts = 0
        openTimeout?.let { main.removeCallbacks(it) }
        openTimeout = null
        lastRx = now
        lastSend = 0.0
        lastProbe = 0.0
        lastTick = 0.0
        rttSmoothed = 0.0
        inputSeq = 0
        history.clear()
        lastButtons = 0
        dirty = true
        setState(State.Connected)

        request("info", emptyList()) { result, _ ->
            val info = result as? JSONObject
            if (info != null) latencyEnabled = info.optBoolean("latency", false)
        }
        ticking = true
        main.removeCallbacks(tickRunnable)
        main.postDelayed(tickRunnable, 8)
        if (wantedPad != null) reclaimWantedPad()
    }

    // MARK: - Sending

    private fun json(id: Int?, method: String, params: List<Int>): String {
        val list = params.joinToString(",")
        return if (id != null) "{\"id\":$id,\"method\":\"$method\",\"params\":[$list]}"
        else "{\"method\":\"$method\",\"params\":[$list]}"
    }

    private fun send(text: String, channel: DataChannel?) {
        if (channel == null || channel.state() != DataChannel.State.OPEN) return
        try {
            channel.send(DataChannel.Buffer(ByteBuffer.wrap(text.toByteArray(Charsets.UTF_8)), false))
        } catch (e: Exception) {
            // Channel closed under us; the state callback handles the reconnect.
        }
    }

    private fun request(method: String, params: List<Int>, completion: ((Any?, RPCError?) -> Unit)? = null) {
        val channel = control
        if (channel == null || channel.state() != DataChannel.State.OPEN) {
            completion?.invoke(null, RPCError(0, tr("Нет соединения", "Not connected")))
            return
        }
        nextId += 1
        if (completion != null) pending[nextId] = completion
        send(json(nextId, method, params), channel)
    }

    private fun flush() {
        val pad = wantedPad
        val channel = input
        if (!ready || pad == null || channel == null || channel.state() != DataChannel.State.OPEN) return
        val s = desired
        // Wi-Fi is backed up: sending more analog frames would only add delay. Skip them, the next tick carries
        // the newest state. Button edges always go out.
        if (s.buttons == lastButtons && channel.bufferedAmount() > 2048) {
            dirty = true
            return
        }
        inputSeq += 1
        val params = ArrayList<Int>()
        params.addAll(listOf(pad, inputSeq, s.buttons, s.lx, s.ly, s.rx, s.ry, s.l2, s.r2, s.touches.size))
        for (t in s.touches) params.addAll(listOf(t.id, t.x, t.y))
        val recent = history.filter { it.first < inputSeq }.takeLast(4)
        params.add(recent.size)
        for (h in recent) params.addAll(listOf(h.first, h.second))
        send(json(null, "i", params), channel)
        if (s.buttons != lastButtons) {
            history.add(Pair(inputSeq, s.buttons))
            while (history.size > 4) history.removeAt(0)
            lastButtons = s.buttons
        }
        lastSend = now
        dirty = false
    }

    /**
     * Runs every 8 ms while connected: sends changed input, a steady heartbeat of the current state (~30 per
     * second even when nothing changes, which repairs any lost packet within 33 ms), link probes twice a second,
     * and watches the link. Same timings as the iOS app.
     */
    private fun tick() {
        val t = now
        // If the app was blocked for a moment (a settings screen, a layout rebuild, a system dialog), the PS4's
        // answers are still waiting in the queue: a quiet link is not a dead link yet.
        if (lastTick > 0 && t - lastTick > 0.5) lastRx = t
        lastTick = t

        if (dirty) {
            flush()
        } else if (resends > 0 && wantedPad != null) {
            flush()
        } else if (wantedPad != null && t - lastSend >= 0.033) {
            flush()
        }
        if (resends > 0) resends -= 1
        if (t - lastProbe >= 0.5) {
            lastProbe = t
            probeSeq += 1
            send(json(null, "e", listOf(probeSeq, (t * 1000).toInt())), input)
        }
        // Probes travel over the unreliable channel: a few lost ones must not reconnect.
        // Only a link that has been silent for 8 seconds counts as lost.
        if (t - lastRx > 8.0) {
            fail(serial, tr("Связь с PS4 потеряна", "Lost contact with the PS4"))
        }
    }

    // MARK: - Receiving

    private fun handle(text: String) {
        lastRx = now
        val obj = try { JSONObject(text) } catch (e: Exception) { return }

        if (obj.has("id") && !obj.isNull("id")) {
            val id = obj.optInt("id", -1)
            val completion = pending.remove(id)
            if (obj.has("result")) {
                completion?.invoke(obj.opt("result"), null)
            } else {
                val e = obj.optJSONObject("error")
                if (e != null) completion?.invoke(null, RPCError(e.optInt("code", 0), e.optString("message", "")))
                else completion?.invoke(null, RPCError(0, ""))
            }
            return
        }
        val method = obj.optString("method", "")
        if (method.isEmpty()) return
        when (method) {
            "s" -> handleStatus(obj.opt("params"))
            "v" -> {
                val p = obj.optJSONArray("params")
                if (p != null && p.length() >= 3) onRumble?.invoke(p.optInt(0), p.optInt(1), p.optInt(2))
            }
            "e" -> {
                val p = obj.optJSONArray("params")
                if (p != null && p.length() >= 2) {
                    val rtt = maxOf(0, (now * 1000).toInt() - p.optInt(1))
                    rttSmoothed = if (rttSmoothed == 0.0) rtt.toDouble() else rttSmoothed * 0.7 + rtt * 0.3
                    onRTT?.invoke(Math.round(rttSmoothed).toInt())
                    if (latencyEnabled) send(json(null, "latency", listOf(p.optInt(0), minOf(rtt, 60000))), input)
                }
            }
            "error" -> {
                val p = obj.optJSONObject("params")
                val message = p?.optString("message", null)
                if (!message.isNullOrEmpty()) onNotice?.invoke(message)
            }
        }
    }

    private fun handleStatus(value: Any?) {
        val status = value as? JSONObject ?: return
        val list: JSONArray = status.optJSONArray("pads") ?: return
        val parsed = ArrayList<PadInfo>()
        for (i in 0 until list.length()) {
            val p = list.optJSONObject(i) ?: continue
            val colorArray = p.optJSONArray("color")
            val color = if (colorArray != null) List(colorArray.length()) { colorArray.optInt(it) } else emptyList<Int>()
            val lightArray = p.optJSONArray("light")
            val light = lightArray?.let { a -> List(a.length()) { a.optInt(it) } }
            parsed.add(PadInfo(
                pad = p.optInt("pad", 0),
                name = p.optString("name", ""),
                user = p.optString("user", ""),
                state = p.optString("state", ""),
                mine = p.optBoolean("mine", false),
                clients = p.optInt("clients", 0),
                color = color,
                light = light,
            ))
        }
        pads = parsed
        onStatus?.invoke(parsed)
        // The PS4 freed our controller (the user logged out there): drop the selection, don't re-claim.
        val wanted = wantedPad
        if (wanted != null && !claimInFlight) {
            val info = parsed.firstOrNull { it.pad == wanted }
            if (info != null && !info.mine && info.state == "free") {
                wantedPad = null
                onPadLost?.invoke()
            }
        }
    }

    private fun channelChanged(channel: DataChannel) {
        if (channel !== control && channel !== input) return
        when (channel.state()) {
            DataChannel.State.OPEN -> {
                if (control?.state() == DataChannel.State.OPEN && input?.state() == DataChannel.State.OPEN) peerReady()
            }
            DataChannel.State.CLOSED -> fail(serial, tr("Соединение закрыто", "Connection closed"))
            else -> {}
        }
    }

    // MARK: - DataChannel.Observer

    private inner class ChannelObserver(private val channel: DataChannel) : DataChannel.Observer {
        override fun onBufferedAmountChange(previousAmount: Long) {}

        override fun onStateChange() {
            main.post { channelChanged(channel) }
        }

        override fun onMessage(buffer: DataChannel.Buffer) {
            val data = buffer.data
            val bytes = ByteArray(data.remaining())
            data.get(bytes)
            val text = String(bytes, Charsets.UTF_8)
            main.post { handle(text) }
        }
    }

    companion object {
        private const val USER_AGENT =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"

        @Volatile private var factoryInstance: PeerConnectionFactory? = null

        private fun factory(context: Context): PeerConnectionFactory {
            factoryInstance?.let { return it }
            synchronized(this) {
                factoryInstance?.let { return it }
                PeerConnectionFactory.initialize(
                    PeerConnectionFactory.InitializationOptions.builder(context.applicationContext)
                        .createInitializationOptions()
                )
                val created = PeerConnectionFactory.builder().createPeerConnectionFactory()
                factoryInstance = created
                return created
            }
        }
    }
}
