import Foundation
import WebRTC

struct PadInfo {
    var pad: Int
    var name: String
    var user: String
    var state: String   // free, connecting, select, ready, paused, error
    var mine: Bool
    var clients: Int
    var color: [Int]
    var light: [Int]?     // real brightness; nil with an older PKG or before the bar is lit
}

struct RPCError {
    var code: Int
    var message: String
}

/// Talks to the Control4Free service on the PS4 exactly like the web page does (docs/protocol.md):
/// POST an SDP offer to /rtc, then use two negotiated data channels, `control` (id 0, reliable)
/// and `input` (id 1, unordered, no retransmits). Everything here runs on the main thread.
final class PS4Client: NSObject, RTCPeerConnectionDelegate, RTCDataChannelDelegate {
    enum State: Equatable {
        case idle, connecting, connected, reconnecting
        case failed(String)
    }

    // Callbacks, set by whichever screen is showing.
    var onState: ((State) -> Void)?
    var onStatus: (([PadInfo]) -> Void)?
    var onRumble: ((Int, Int, Int) -> Void)?   // pad, large, small
    var onRTT: ((Int) -> Void)?
    var onNotice: ((String) -> Void)?
    var onPadLost: (() -> Void)?

    private(set) var state: State = .idle
    private(set) var host = ""
    private(set) var pads: [PadInfo] = []
    /// The controller this device wants. Re-claimed automatically after a reconnect.
    private(set) var wantedPad: Int?

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 6
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        return URLSession(configuration: config)
    }()

    private var pc: RTCPeerConnection?
    private var control: RTCDataChannel?
    private var input: RTCDataChannel?
    /// Bumped whenever a peer is created or torn down; stale callbacks compare against it.
    private var serial = 0
    private var everConnected = false
    private var ready = false
    private var openTimeout: DispatchWorkItem?
    private var timer: Timer?

    private var nextId = 0
    private var pending: [Int: (Any?, RPCError?) -> Void] = [:]
    private var claimInFlight = false
    private var latencyEnabled = false
    /// Consecutive failed attempts since the last good connection (drives the reconnect back-off).
    private var reconnectAttempts = 0
    /// Tries made to get our controller back after a reconnect.
    private var reclaimAttempts = 0

    // Input state
    private var desired = PadState()
    private var resends = 0
    private var dirty = false
    private var inputSeq = 0
    private var history: [(seq: Int, buttons: Int)] = []
    private var lastButtons = 0
    private var lastSend: TimeInterval = 0
    private var lastRx: TimeInterval = 0
    private var lastProbe: TimeInterval = 0
    private var lastTick: TimeInterval = 0
    private var rttSmoothed: Double = 0
    private var probeSeq = 0

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - Public API

    func clearHandlers() {
        onState = nil; onStatus = nil; onRumble = nil; onRTT = nil; onNotice = nil; onPadLost = nil
    }

    func connect(host: String) {
        self.host = host
        everConnected = false
        didInitialGet = false
        pads = []
        wantedPad = nil
        openPeer()
    }

    func disconnect() {
        closePeer()
        everConnected = false
        didInitialGet = false
        wantedPad = nil
        pads = []
        setState(.idle)
    }

    /// Ask for one controller (0...3). The answer can take up to ~18 s while the PS4 creates it.
    func claim(_ pad: Int, completion: ((String?) -> Void)? = nil) {
        wantedPad = pad
        claimInFlight = true
        request("claim", [pad]) { [weak self] result, error in
            guard let self = self else { return }
            self.claimInFlight = false
            if let result = result {
                self.handleStatus(result)
                completion?(nil)
            } else {
                if error?.code == 409 || error?.code == 503 { self.wantedPad = nil }
                completion?(error?.message ?? tr("Не удалось занять контроллер", "Couldn't claim the controller"))
            }
        }
    }

    /// After a reconnect the PS4 may still hold the controller for our previous (dead) connection and answer
    /// 409/503 for a few seconds. Giving up on the first answer would silently stop all input while the screen
    /// still says "connected", so the claim is retried for ~12 s before the controller is reported as lost.
    private func reclaimWantedPad() {
        guard let pad = wantedPad else { return }
        reclaimAttempts = 0
        claimInFlight = true   // stays true for the whole retry period: status updates must not drop the pad meanwhile
        attemptReclaim(pad, token: serial)
    }

    private func attemptReclaim(_ pad: Int, token: Int) {
        guard token == serial, wantedPad == pad else { claimInFlight = false; return }
        request("claim", [pad]) { [weak self] result, error in
            guard let self = self, token == self.serial, self.wantedPad == pad else { return }
            if let result = result {
                self.claimInFlight = false
                self.reclaimAttempts = 0
                self.handleStatus(result)
                return
            }
            if self.reclaimAttempts < 12 {
                self.reclaimAttempts += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.attemptReclaim(pad, token: token)
                }
            } else {
                self.claimInFlight = false
                self.wantedPad = nil
                self.onPadLost?()
            }
        }
    }

    func leave(_ pad: Int) {
        if wantedPad == pad { wantedPad = nil }
        request("leave", [pad]) { [weak self] result, _ in
            if let result = result { self?.handleStatus(result) }
        }
    }

    /// Test if the PS4's HTTP server is reachable and responding.
    /// Calls completion with (true, versionString) on success, (false, errorMessage) on failure.
    func testConnection(host: String, completion: @escaping (Bool, String) -> Void) {
        guard let url = URL(string: "http://\(host)/") else {
            completion(false, "Invalid URL")
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 5)
        request.httpMethod = "GET"
        session.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(false, tr("Сеть: \(error.localizedDescription)", "Network: \(error.localizedDescription)"))
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    completion(false, tr("Нет HTTP-ответа", "No HTTP response"))
                    return
                }
                if http.statusCode == 200, let data = data, let text = String(data: data, encoding: .utf8) {
                    // Try to extract version from the HTML page
                    var version = "OK"
                    if let range = text.range(of: "Control4Free") {
                        let after = text[range.upperBound...]
                        if let vRange = after.range(of: #"[\d.]{3,}"#, options: .regularExpression) {
                            version = "v" + String(after[vRange])
                        }
                    }
                    completion(true, tr("PS4 доступна (\(version))", "PS4 reachable (\(version))"))
                } else {
                    completion(false, tr("PS4 ответила кодом \(http.statusCode)", "PS4 replied with code \(http.statusCode)"))
                }
            }
        }.resume()
    }

    /// Latest controller state from the screen. Button changes go out immediately, analog changes at up to ~120 Hz.
    func setInput(_ state: PadState) {
        let buttonsChanged = state.buttons != desired.buttons || state.l2 != desired.l2 || state.r2 != desired.r2
        desired = state
        dirty = true
        if buttonsChanged {
            flush()
            // The input channel is unreliable: a lost "pressed" or "released" packet would leave a button stuck
            // (one tap = many shots, R2 only working after another button). So the new state is repeated a few times.
            resends = 4
        }
    }

    // MARK: - Connection

    private func setState(_ new: State) {
        state = new
        onState?(new)
    }

    private func openPeer() {
        closePeer()
        setState(everConnected ? .reconnecting : .connecting)

        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        // PS4 uses ICE-lite: it provides its host candidate in the answer.
        // Per protocol.md: "Create an RTCPeerConnection with no STUN or TURN servers."
        config.iceServers = []
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = PS4Client.factory.peerConnection(with: config, constraints: constraints, delegate: self) else {
            fail(serial, tr("Не удалось создать WebRTC-соединение", "Couldn't create the WebRTC connection"))
            return
        }
        let controlConfig = RTCDataChannelConfiguration()
        controlConfig.isNegotiated = true
        controlConfig.channelId = 0
        controlConfig.isOrdered = true
        let inputConfig = RTCDataChannelConfiguration()
        inputConfig.isNegotiated = true
        inputConfig.channelId = 1
        inputConfig.isOrdered = false
        inputConfig.maxRetransmits = 0
        guard let control = pc.dataChannel(forLabel: "control", configuration: controlConfig),
              let input = pc.dataChannel(forLabel: "input", configuration: inputConfig) else {
            pc.close()
            fail(serial, tr("Не удалось создать каналы данных", "Couldn't create the data channels"))
            return
        }
        control.delegate = self
        input.delegate = self
        self.pc = pc
        self.control = control
        self.input = input
        let id = serial

        let timeout = DispatchWorkItem { [weak self] in
            self?.fail(id, tr("PS4 не отвечает по UDP 4264. Проверьте сеть (гостевая сеть и изоляция клиентов мешают).",
                              "The PS4 isn't answering on UDP 4264. Check the network (guest Wi-Fi and client isolation block it)."))
        }
        openTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)

        pc.offer(for: constraints) { [weak self] offer, error in
            DispatchQueue.main.async {
                guard let self = self, id == self.serial else { return }
                guard let offer = offer else {
                    self.fail(id, error?.localizedDescription ?? "offer")
                    return
                }
                pc.setLocalDescription(offer) { error in
                    DispatchQueue.main.async {
                        guard id == self.serial else { return }
                        if let error = error {
                            self.fail(id, error.localizedDescription)
                            return
                        }
                        self.post(offer: pc.localDescription?.sdp ?? offer.sdp, id: id, pc: pc)
                    }
                }
            }
        }
    }

    /// Tracks whether we've done the initial GET to establish session
    private var didInitialGet = false

    private func post(offer: String, id: Int, pc: RTCPeerConnection) {
        guard let url = URL(string: "http://\(host)/rtc") else {
            fail(id, "URL")
            return
        }

        // If we haven't done the initial GET yet, do it first to establish cookies/session like a browser
        if !didInitialGet {
            didInitialGet = true
            doInitialGetThenPost(offer: offer, id: id, pc: pc)
            return
        }

        sendPostRequest(offer: offer, id: id, pc: pc)
    }

    private func doInitialGetThenPost(offer: String, id: Int, pc: RTCPeerConnection) {
        guard let getUrl = URL(string: "http://\(host)/") else {
            fail(id, "URL")
            return
        }
        var getRequest = URLRequest(url: getUrl, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 6)
        getRequest.httpMethod = "GET"
        // Browser-like headers for initial page load
        getRequest.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        getRequest.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        getRequest.setValue("keep-alive", forHTTPHeaderField: "Connection")
        getRequest.setValue("upgrade-insecure-requests", forHTTPHeaderField: "Sec-Fetch-Dest")
        getRequest.setValue("navigate", forHTTPHeaderField: "Sec-Fetch-Mode")
        getRequest.setValue("none", forHTTPHeaderField: "Sec-Fetch-Site")
        getRequest.setValue("?1", forHTTPHeaderField: "Sec-Fetch-User")

        session.dataTask(with: getRequest) { [weak self] _, _, error in
            DispatchQueue.main.async {
                guard let self = self, id == self.serial else { return }
                if let error = error {
                    self.fail(id, error.localizedDescription)
                    return
                }
                // Initial GET done, now send the POST with SDP offer
                self.sendPostRequest(offer: offer, id: id, pc: pc)
            }
        }.resume()
    }

    private func sendPostRequest(offer: String, id: Int, pc: RTCPeerConnection) {
        guard let url = URL(string: "http://\(host)/rtc") else {
            fail(id, "URL")
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 6)
        request.httpMethod = "POST"
        let bodyData = offer.data(using: .utf8) ?? Data()
        request.httpBody = bodyData
        // Use application/sdp as Content-Type like browsers do for SDP
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.setValue("\(bodyData.count)", forHTTPHeaderField: "Content-Length")
        // Full browser-like headers
        let origin = "http://\(host)"
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue(origin + "/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        request.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
        request.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        request.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")

        session.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self, id == self.serial else { return }
                guard error == nil, let http = response as? HTTPURLResponse, let data = data else {
                    self.fail(id, error?.localizedDescription ?? tr("Нет ответа от PS4", "No answer from the PS4"))
                    return
                }
                guard http.statusCode == 200, let answer = String(data: data, encoding: .utf8) else {
                    self.fail(id, self.httpMessage(http.statusCode))
                    return
                }
                pc.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer)) { error in
                    DispatchQueue.main.async {
                        if let error = error, id == self.serial { self.fail(id, error.localizedDescription) }
                    }
                }
            }
        }.resume()
    }

    private func httpMessage(_ code: Int) -> String {
        switch code {
        case 503: return tr("Служба на PS4 занята или недоступна (503)", "The PS4 service is busy or unavailable (503)")
        case 403: return tr("PS4 отклонила подключение (403)", "The PS4 refused the connection (403)")
        case 404: return tr("Эндпоинт /rtc не найден (404). Убедитесь, что Control4Free запущен на PS4 (в GoldHEN) и это актуальная версия с поддержкой WebRTC.", "Endpoint /rtc not found (404). Make sure Control4Free is running on PS4 (in GoldHEN) and it's a recent version with WebRTC support.")
        default: return tr("PS4 ответила кодом \(code)", "The PS4 answered with code \(code)")
        }
    }

    /// One attempt is over. Before the first success this reports the error; afterwards it retries until `disconnect()`.
    private func fail(_ id: Int, _ message: String) {
        guard id == serial else { return }
        closePeer()
        if everConnected {
            didInitialGet = false // Re-establish session on reconnect
            setState(.reconnecting)
            let token = serial
            // 1.5 s, 2 s, 2.5 s ... up to 5 s: quick recovery from a blip, no hammering when the PS4 is gone.
            let delay = min(5.0, 1.5 + 0.5 * Double(reconnectAttempts))
            reconnectAttempts += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, token == self.serial else { return }
                self.openPeer()
            }
        } else {
            setState(.failed(message))
        }
    }

    private func closePeer() {
        serial += 1
        openTimeout?.cancel()
        openTimeout = nil
        timer?.invalidate()
        timer = nil
        control?.delegate = nil
        input?.delegate = nil
        pc?.delegate = nil
        pc?.close()
        pc = nil
        control = nil
        input = nil
        ready = false
        claimInFlight = false
        pending.removeAll()
    }

    private func peerReady() {
        guard !ready else { return }
        ready = true
        everConnected = true
        reconnectAttempts = 0
        openTimeout?.cancel()
        lastRx = now
        lastSend = 0
        lastProbe = 0
        lastTick = 0
        rttSmoothed = 0
        inputSeq = 0
        history = []
        lastButtons = 0
        dirty = true
        setState(.connected)

        request("info", []) { [weak self] result, _ in
            if let info = result as? [String: Any] { self?.latencyEnabled = (info["latency"] as? Bool) ?? false }
        }
        let t = Timer(timeInterval: 0.008, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if wantedPad != nil { reclaimWantedPad() }
    }

    // MARK: - Sending

    private func json(id: Int?, _ method: String, _ params: [Int]) -> String {
        let list = params.map { String($0) }.joined(separator: ",")
        if let id = id { return "{\"id\":\(id),\"method\":\"\(method)\",\"params\":[\(list)]}" }
        return "{\"method\":\"\(method)\",\"params\":[\(list)]}"
    }

    private func send(_ text: String, on channel: RTCDataChannel?) {
        guard let channel = channel, channel.readyState == .open, let data = text.data(using: .utf8) else { return }
        _ = channel.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    private func request(_ method: String, _ params: [Int], completion: ((Any?, RPCError?) -> Void)? = nil) {
        guard let channel = control, channel.readyState == .open else {
            completion?(nil, RPCError(code: 0, message: tr("Нет соединения", "Not connected")))
            return
        }
        nextId += 1
        if let completion = completion { pending[nextId] = completion }
        send(json(id: nextId, method, params), on: channel)
    }

    private func flush() {
        guard ready, let pad = wantedPad, let channel = input, channel.readyState == .open else { return }
        let s = desired
        // Wi-Fi is backed up: sending more analog frames would only add delay (this is how ping creeps up).
        // Skip them, the next tick carries the newest state. Button edges always go out.
        if s.buttons == lastButtons && channel.bufferedAmount > 2048 {
            dirty = true
            return
        }
        inputSeq += 1
        var params: [Int] = [pad, inputSeq, s.buttons, s.lx, s.ly, s.rx, s.ry, s.l2, s.r2, s.touches.count]
        for t in s.touches { params += [t.id, t.x, t.y] }
        let recent = history.filter { $0.seq < inputSeq }.suffix(4)
        params.append(recent.count)
        for h in recent { params += [h.seq, h.buttons] }
        send(json(id: nil, "i", params), on: channel)
        if s.buttons != lastButtons {
            history.append((seq: inputSeq, buttons: s.buttons))
            if history.count > 4 { history.removeFirst(history.count - 4) }
            lastButtons = s.buttons
        }
        lastSend = now
        dirty = false
    }

    /// Runs every 8 ms while connected: sends changed input, a steady heartbeat of the current state (~30 per
    /// second even when nothing changes, which also repairs any lost packet within 33 ms and keeps the phone's
    /// Wi-Fi radio awake), link probes twice a second, and watches the link.
    private func tick() {
        let t = now
        // If this app was blocked for a moment (an alert, a layout rebuild, a system dialog, going inactive), the
        // PS4's answers are still waiting in the queue: a quiet link is not a dead link yet.
        if lastTick > 0 && t - lastTick > 0.5 { lastRx = t }
        lastTick = t

        if dirty {
            flush()
        } else if resends > 0 && wantedPad != nil {
            flush()
        } else if wantedPad != nil && t - lastSend >= 0.033 {
            flush()
        }
        if resends > 0 { resends -= 1 }
        if t - lastProbe >= 0.5 {
            lastProbe = t
            probeSeq += 1
            send(json(id: nil, "e", [probeSeq, Int(t * 1000)]), on: input)
        }
        // The probes travel over the unreliable channel; with ~2 per second a few lost ones must not
        // reconnect: only a link that has been silent for 8 seconds counts as lost.
        if t - lastRx > 8.0 {
            fail(serial, tr("Связь с PS4 потеряна", "Lost contact with the PS4"))
        }
    }

    // MARK: - Receiving

    private func handle(_ text: String, receivedAt: TimeInterval) {
        lastRx = max(lastRx, receivedAt)
        guard let data = text.data(using: .utf8),
              let any = try? JSONSerialization.jsonObject(with: data),
              let object = any as? [String: Any] else { return }

        if let id = object["id"] as? Int {
            let completion = pending.removeValue(forKey: id)
            if let result = object["result"] {
                completion?(result, nil)
            } else if let e = object["error"] as? [String: Any] {
                completion?(nil, RPCError(code: (e["code"] as? Int) ?? 0, message: (e["message"] as? String) ?? ""))
            } else {
                completion?(nil, RPCError(code: 0, message: ""))
            }
            return
        }
        guard let method = object["method"] as? String else { return }
        switch method {
        case "s":
            handleStatus(object["params"])
        case "v":
            if let p = object["params"] as? [Int], p.count >= 3 { onRumble?(p[0], p[1], p[2]) }
        case "e":
            if let p = object["params"] as? [Int], p.count >= 2 {
                // Measured at arrival, so a busy main thread (UI work) does not show up as a ping spike
                let rtt = max(0, Int(receivedAt * 1000) - p[1])
                rttSmoothed = rttSmoothed == 0 ? Double(rtt) : rttSmoothed * 0.7 + Double(rtt) * 0.3
                onRTT?(Int(rttSmoothed.rounded()))
                if latencyEnabled { send(json(id: nil, "latency", [p[0], min(rtt, 60000)]), on: input) }
            }
        case "error":
            if let p = object["params"] as? [String: Any], let message = p["message"] as? String { onNotice?(message) }
        default:
            break
        }
    }

    private func handleStatus(_ value: Any?) {
        guard let status = value as? [String: Any], let list = status["pads"] as? [[String: Any]] else { return }
        pads = list.map { p in
            PadInfo(pad: (p["pad"] as? Int) ?? 0,
                    name: (p["name"] as? String) ?? "",
                    user: (p["user"] as? String) ?? "",
                    state: (p["state"] as? String) ?? "",
                    mine: (p["mine"] as? Bool) ?? false,
                    clients: (p["clients"] as? Int) ?? 0,
                    color: (p["color"] as? [Int]) ?? [],
                    light: p["light"] as? [Int])
        }
        onStatus?(pads)
        // The PS4 freed our controller (the user logged out there): drop the selection, don't re-claim.
        if let wanted = wantedPad, !claimInFlight,
           let info = pads.first(where: { $0.pad == wanted }), !info.mine, info.state == "free" {
            wantedPad = nil
            onPadLost?()
        }
    }

    private func channelChanged(_ channel: RTCDataChannel) {
        guard channel === control || channel === input else { return }
        switch channel.readyState {
        case .open:
            if control?.readyState == .open && input?.readyState == .open { peerReady() }
        case .closed:
            fail(serial, tr("Соединение закрыто", "Connection closed"))
        default:
            break
        }
    }

    // MARK: - RTCDataChannelDelegate

    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        DispatchQueue.main.async { self.channelChanged(dataChannel) }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let text = String(data: buffer.data, encoding: .utf8) else { return }
        let arrived = ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.async { self.handle(text, receivedAt: arrived) }
    }

    // MARK: - RTCPeerConnectionDelegate

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        guard newState == .failed || newState == .closed else { return }
        DispatchQueue.main.async {
            guard peerConnection === self.pc else { return }
            self.fail(self.serial, tr("Соединение с PS4 прервано", "The connection to the PS4 dropped"))
        }
    }
}
