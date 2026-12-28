import AppKit
import Network
import CryptoKit
import CoreImage

func deskCarLANAddress() -> String? {
    var addrs: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&addrs) == 0 else { return nil }
    defer { freeifaddrs(addrs) }
    var found: [(String, String)] = []
    var ptr = addrs
    while let p = ptr {
        let ifa = p.pointee
        ptr = ifa.ifa_next
        guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
        let name = String(cString: ifa.ifa_name)
        if (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) != 0 { continue }
        if (ifa.ifa_flags & UInt32(IFF_UP)) == 0 { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            let ip = String(cString: host)
            if ip.hasPrefix("169.254.") { continue }
            found.append((name, ip))
        }
    }
    if let en0 = found.first(where: { $0.0 == "en0" }) { return en0.1 }
    let skip = ["utun", "awdl", "llw", "ipsec", "bridge"]
    if let other = found.first(where: { f in !skip.contains(where: { f.0.hasPrefix($0) }) }) { return other.1 }
    return found.first?.1
}

final class Guest {
    let id: UUID
    let slot: Int
    var name: String
    let car = CarSim()
    var lastSeen = CACurrentMediaTime()
    var respawnPending = false

    init(id: UUID, slot: Int) {
        self.id = id
        self.slot = slot
        self.name = "P\(slot)"
        car.isGuest = true
        car.label = name
        car.styleIndex = (slot - 1) % carStyles.count
        car.guestSpeed = .sport
        car.guestDrift = true
    }
}

final class ClientConnection {
    let id = UUID()
    let conn: NWConnection
    var buffer = Data()
    var upgraded = false
    var closed = false
    var fragmentOpcode: UInt8? = nil
    var fragmentData = Data()
    weak var server: MultiplayerServer?

    init(_ c: NWConnection, server: MultiplayerServer) {
        conn = c
        self.server = server
    }

    func start() {
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.finish()
            default: break
            }
        }
        conn.start(queue: .main)
        receive()
    }

    func finish() {
        guard !closed else { return }
        closed = true
        conn.cancel()
        server?.connectionClosed(self)
    }

    func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let d = data, !d.isEmpty {
                self.buffer.append(d)
                self.process()
            }
            if isComplete || error != nil {
                self.finish()
                return
            }
            if !self.closed { self.receive() }
        }
    }

    func send(_ data: Data, closeAfter: Bool = false) {
        conn.send(content: data, completion: .contentProcessed { [weak self] _ in
            if closeAfter { self?.conn.cancel() }
        })
    }

    func process() {
        if !upgraded {
            guard let range = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 16384 { conn.cancel() }
                return
            }
            let headerData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            handleHTTP(String(decoding: headerData, as: UTF8.self))
            if !upgraded { return }
        }
        if upgraded { processFrames() }
    }

    func handleHTTP(_ header: String) {
        let lines = header.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        let path = parts.count >= 2 ? String(parts[1]) : "/"
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            if let i = l.firstIndex(of: ":") {
                headers[l[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        if path.hasPrefix("/ws"), let key = headers["sec-websocket-key"],
           (headers["upgrade"] ?? "").lowercased() == "websocket" {
            guard server?.canAcceptGuest() ?? false else {
                let body = "Full"
                send(Data("HTTP/1.1 503 Service Unavailable\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8), closeAfter: true)
                return
            }
            let accept = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
            let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
            send(Data(resp.utf8))
            upgraded = true
            server?.guestConnected(self)
            return
        }
        if path == "/" || path.hasPrefix("/?") || path.hasPrefix("/index") {
            let body = Data(controllerHTML.utf8)
            var resp = Data("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
            resp.append(body)
            send(resp, closeAfter: true)
            return
        }
        let body = "Not found"
        send(Data("HTTP/1.1 404 Not Found\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8), closeAfter: true)
    }

    static func frame(opcode: UInt8, payload: Data) -> Data {
        var out = Data()
        out.append(0x80 | opcode)
        if payload.count < 126 {
            out.append(UInt8(payload.count))
        } else if payload.count < 65536 {
            out.append(126)
            out.append(UInt8(payload.count >> 8))
            out.append(UInt8(payload.count & 0xff))
        } else {
            out.append(127)
            for i in (0..<8).reversed() { out.append(UInt8((UInt64(payload.count) >> (8 * UInt64(i))) & 0xff)) }
        }
        out.append(payload)
        return out
    }

    func sendText(_ s: String) {
        send(ClientConnection.frame(opcode: 1, payload: Data(s.utf8)))
    }

    func processFrames() {
        while true {
            let bytes = [UInt8](buffer)
            guard bytes.count >= 2 else { return }
            let fin = bytes[0] & 0x80 != 0
            let opcode = bytes[0] & 0x0f
            let masked = bytes[1] & 0x80 != 0
            var len = Int(bytes[1] & 0x7f)
            var idx = 2
            if len == 126 {
                guard bytes.count >= 4 else { return }
                len = Int(bytes[2]) << 8 | Int(bytes[3])
                idx = 4
            } else if len == 127 {
                guard bytes.count >= 10 else { return }
                var l: UInt64 = 0
                for i in 0..<8 { l = (l << 8) | UInt64(bytes[2 + i]) }
                if l > 1_000_000 { conn.cancel(); return }
                len = Int(l)
                idx = 10
            }
            if len > 1_000_000 { conn.cancel(); return }
            var mask: [UInt8] = [0, 0, 0, 0]
            if masked {
                guard bytes.count >= idx + 4 else { return }
                mask = Array(bytes[idx..<idx + 4])
                idx += 4
            }
            guard bytes.count >= idx + len else { return }
            var payload = Array(bytes[idx..<idx + len])
            if masked { for i in 0..<payload.count { payload[i] ^= mask[i % 4] } }
            buffer.removeSubrange(buffer.startIndex..<buffer.index(buffer.startIndex, offsetBy: idx + len))

            switch opcode {
            case 0x0, 0x1, 0x2:
                if opcode != 0x0 { fragmentOpcode = opcode; fragmentData.removeAll() }
                fragmentData.append(contentsOf: payload)
                if fin {
                    if fragmentOpcode == 0x1 || fragmentOpcode == 0x2 {
                        server?.receivedMessage(self, String(decoding: fragmentData, as: UTF8.self))
                    }
                    fragmentOpcode = nil
                    fragmentData.removeAll()
                }
            case 0x8:
                send(ClientConnection.frame(opcode: 0x8, payload: Data()), closeAfter: true)
                finish()
                return
            case 0x9:
                send(ClientConnection.frame(opcode: 0xA, payload: Data(payload)))
            case 0xA:
                server?.receivedMessage(self, "")
            default:
                break
            }
        }
    }
}

final class MultiplayerServer {
    static let preferredPort: UInt16 = 47892
    static let maxGuests = 8
    static let timeout: TimeInterval = 12

    private(set) var running = false
    private(set) var port: UInt16 = 0
    private var listener: NWListener?
    private var connections: [UUID: ClientConnection] = [:]
    private(set) var guests: [UUID: Guest] = [:]
    private(set) var fading: [CarSim] = []
    var onChange: (() -> Void)?

    var guestCount: Int { guests.count }

    var urlString: String {
        let ip = deskCarLANAddress() ?? "localhost"
        return "http://\(ip):\(port)"
    }

    func start() {
        guard !running && listener == nil else { return }
        if startListener(port: NWEndpoint.Port(rawValue: MultiplayerServer.preferredPort)) { return }
        _ = startListener(port: .any)
    }

    private func startListener(port p: NWEndpoint.Port?) -> Bool {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l: NWListener
            if let p, p != .any { l = try NWListener(using: params, on: p) }
            else { l = try NWListener(using: params) }
            l.newConnectionHandler = { [weak self] c in
                guard let self else { c.cancel(); return }
                let cc = ClientConnection(c, server: self)
                self.connections[cc.id] = cc
                cc.start()
            }
            l.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.port = l.port?.rawValue ?? 0
                    self.running = true
                    self.onChange?()
                case .failed:
                    l.cancel()
                    if self.listener === l {
                        self.listener = nil
                        if let p, p != .any {
                            _ = self.startListener(port: .any)
                        } else {
                            self.running = false
                            self.onChange?()
                        }
                    }
                default: break
                }
            }
            listener = l
            l.start(queue: .main)
            return true
        } catch {
            return false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for c in connections.values { c.conn.cancel() }
        connections.removeAll()
        for g in guests.values { beginFade(g.car) }
        guests.removeAll()
        running = false
        port = 0
        onChange?()
    }

    func canAcceptGuest() -> Bool { guests.count < MultiplayerServer.maxGuests }

    func guestConnected(_ c: ClientConnection) {
        var slot = 2
        let used = Set(guests.values.map { $0.slot })
        while used.contains(slot) { slot += 1 }
        let g = Guest(id: c.id, slot: slot)
        guests[c.id] = g
        c.sendText("{\"slot\":\(slot),\"name\":\"\(g.name)\",\"styles\":\(carStyles.count)}")
        onChange?()
    }

    func connectionClosed(_ c: ClientConnection) {
        connections[c.id] = nil
        if let g = guests.removeValue(forKey: c.id) {
            beginFade(g.car)
            onChange?()
        }
    }

    private func beginFade(_ car: CarSim) {
        car.externalSteer = 0
        car.externalThrottle = 0
        fading.append(car)
    }

    func receivedMessage(_ c: ClientConnection, _ text: String) {
        guard let g = guests[c.id] else { return }
        g.lastSeen = CACurrentMediaTime()
        guard !text.isEmpty, let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let v = obj["steer"] as? Double { g.car.externalSteer = CGFloat(min(max(v, -1), 1)) }
        if let v = obj["throttle"] as? Double { g.car.externalThrottle = CGFloat(min(max(v, -1), 1)) }
        if let v = obj["drift"] as? Bool { g.car.guestDrift = v }
        if let v = obj["style"] as? Int { g.car.styleIndex = min(max(v, 0), carStyles.count - 1) }
        if let v = obj["speed"] as? String {
            switch v {
            case "chill": g.car.guestSpeed = .chill
            case "plaid": g.car.guestSpeed = .plaid
            default: g.car.guestSpeed = .sport
            }
        }
        if let v = obj["respawn"] as? Bool, v { g.respawnPending = true }
        if let v = obj["name"] as? String {
            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                g.name = String(trimmed.prefix(12))
                g.car.label = g.name
            }
        }
    }

    func checkTimeouts() {
        let now = CACurrentMediaTime()
        for (id, g) in guests where now - g.lastSeen > MultiplayerServer.timeout {
            guests[id] = nil
            beginFade(g.car)
            if let c = connections[id] { c.conn.cancel() }
            connections[id] = nil
            onChange?()
        }
    }

    func updateFades() {
        let now = CACurrentMediaTime()
        for car in fading {
            car.fadeAlpha = max(0, car.fadeAlpha - CGFloat(1.0 / 60.0) / 1.2)
        }
        fading.removeAll { car in
            guard car.fadeAlpha <= 0 else { return false }
            let lGone = car.tracksL.last.map { now - $0.t > CarSim.trackLifetime } ?? true
            let rGone = car.tracksR.last.map { now - $0.t > CarSim.trackLifetime } ?? true
            return lGone && rGone
        }
        for car in fading where car.fadeAlpha <= 0 {
            // keep fading tracks alive
            car.fadeLeftovers()
        }
    }
}

let controllerHTML = #"""
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes">
<title>Desktop Drift Controller</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; -webkit-user-select: none; user-select: none; }
  html, body { margin: 0; height: 100%; overflow: hidden; background: #0b0c10; color: #f2f2f5;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; touch-action: none; overscroll-behavior: none; }
  #app { position: fixed; inset: 0; display: flex; flex-direction: column; padding: env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left); }
  #top { display: flex; align-items: center; gap: 8px; padding: 8px 10px; background: #14161c; border-bottom: 1px solid #23262f; flex-wrap: wrap; }
  #brand { font-size: 13px; font-weight: 700; letter-spacing: .04em; color: #f2f2f5; margin-right: 4px; white-space: nowrap; }
  #dot { width: 10px; height: 10px; border-radius: 50%; background: #ff5a5a; flex: none; }
  #dot.on { background: #3ddc84; }
  #name { width: 64px; background: #1e212a; color: #fff; border: 1px solid #333846; border-radius: 8px; padding: 6px; font-size: 15px; text-align: center; -webkit-user-select: text; user-select: text; }
  select { background: #1e212a; color: #fff; border: 1px solid #333846; border-radius: 8px; padding: 6px; font-size: 14px; max-width: 150px; }
  button.small { background: #2a2e3a; color: #fff; border: 1px solid #3a3f4e; border-radius: 8px; padding: 7px 10px; font-size: 14px; }
  #play { flex: 1; display: flex; min-height: 0; }
  #steerZone { flex: 1.1; position: relative; margin: 10px; border-radius: 22px; background: radial-gradient(circle at 50% 50%, #1a1d26, #12141a); border: 1px solid #262a35; overflow: hidden; }
  #steerTrack { position: absolute; left: 8%; right: 8%; top: 50%; height: 6px; margin-top: -3px; border-radius: 3px; background: #2b2f3b; }
  #steerKnob { position: absolute; top: 50%; left: 50%; width: 84px; height: 84px; margin: -42px 0 0 -42px; border-radius: 50%;
    background: radial-gradient(circle at 35% 30%, #ffb15c, #e07b22); box-shadow: 0 6px 18px rgba(0,0,0,.5); }
  #steerLabel { position: absolute; left: 0; right: 0; bottom: 10px; text-align: center; font-size: 12px; color: #8b90a0; letter-spacing: .08em; }
  #pedals { flex: 1; display: flex; flex-direction: column; gap: 10px; margin: 10px 10px 10px 0; }
  .pedal { flex: 1; border-radius: 22px; display: flex; align-items: center; justify-content: center; font-size: 24px; font-weight: 700; letter-spacing: .06em;
    border: 1px solid rgba(255,255,255,.08); }
  #gas { background: linear-gradient(#2fbf71, #1f8f53); }
  #gas.down { filter: brightness(1.2); }
  #brake { background: linear-gradient(#e0554d, #a8332d); }
  #brake.down { filter: brightness(1.2); }
  #drift { flex: 0 0 52px; border-radius: 16px; display: flex; align-items: center; justify-content: center; font-weight: 700; letter-spacing: .08em;
    background: #232734; border: 1px solid #343949; color: #aeb3c2; }
  #drift.on { background: #f2c230; color: #1a1a1a; border-color: #f2c230; }
  @media (orientation: portrait) {
    #play { flex-direction: column; }
    #steerZone { flex: 1; margin-bottom: 6px; }
    #pedals { flex: 1.2; margin: 6px 10px 10px; }
  }
</style>
</head>
<body>
<div id="app">
  <div id="top">
    <div id="brand">Desktop Drift</div>
    <div id="dot"></div>
    <input id="name" maxlength="12" value="P2" aria-label="Player name">
    <select id="style" aria-label="Car style">
      <option value="0">Orange Model Y</option>
      <option value="1">Sports Red</option>
      <option value="2">Cyber Silver</option>
      <option value="3">Rally Blue</option>
      <option value="4">Drift Yellow</option>
      <option value="5">Stealth Black</option>
      <option value="6">Dark Gray Sportage</option>
    </select>
    <select id="speed" aria-label="Speed">
      <option value="chill">Chill</option>
      <option value="sport" selected>Sport</option>
      <option value="plaid">Plaid</option>
    </select>
    <button class="small" id="respawn">Respawn</button>
  </div>
  <div id="play">
    <div id="steerZone">
      <div id="steerTrack"></div>
      <div id="steerKnob"></div>
      <div id="steerLabel">STEER</div>
    </div>
    <div id="pedals">
      <div class="pedal" id="gas">GAS</div>
      <div id="drift">DRIFT</div>
      <div class="pedal" id="brake">BRAKE / REV</div>
    </div>
  </div>
</div>
<script>
(function () {
  var ws = null, connected = false;
  var styleCount = 7;
  var steer = 0, gas = false, brake = false, drift = true, respawn = false;
  var dot = document.getElementById('dot');
  var nameEl = document.getElementById('name');
  var styleEl = document.getElementById('style');
  var speedEl = document.getElementById('speed');
  var driftEl = document.getElementById('drift');
  var knob = document.getElementById('steerKnob');
  var zone = document.getElementById('steerZone');
  var gasEl = document.getElementById('gas');
  var brakeEl = document.getElementById('brake');
  var nameEdited = false;
  var styleTouched = false;

  function connect() {
    try {
      ws = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/ws');
    } catch (e) { setTimeout(connect, 1000); return; }
    ws.onopen = function () { connected = true; dot.classList.add('on'); send(); };
    ws.onclose = function () { connected = false; dot.classList.remove('on'); setTimeout(connect, 800); };
    ws.onerror = function () { try { ws.close(); } catch (e) {} };
    ws.onmessage = function (ev) {
      try {
        var m = JSON.parse(ev.data);
        if (m.name && !nameEdited) nameEl.value = m.name;
        if (typeof m.styles === 'number' && m.styles > 0) styleCount = m.styles;
        if (typeof m.slot === 'number' && !styleTouched) styleEl.value = String((m.slot - 1) % styleCount);
      } catch (e) {}
    };
  }

  function send() {
    if (!connected || !ws || ws.readyState !== 1) return;
    var throttle = (gas ? 1 : 0) - (brake ? 1 : 0);
    var msg = { steer: Math.round(steer * 100) / 100, throttle: throttle, drift: drift,
      style: parseInt(styleEl.value, 10) || 0, speed: speedEl.value, respawn: respawn, name: nameEl.value || '' };
    respawn = false;
    try { ws.send(JSON.stringify(msg)); } catch (e) {}
  }
  setInterval(send, 33);
  document.addEventListener('visibilitychange', function () {
    if (!document.hidden && (!ws || ws.readyState > 1)) connect();
  });

  var steerTouch = null, steerStartX = 0, steerStartVal = 0;
  function setKnob() {
    var rect = zone.getBoundingClientRect();
    var travel = rect.width * 0.42 - 42;
    knob.style.transform = 'translateX(' + (steer * Math.max(travel, 10)) + 'px)';
  }
  zone.addEventListener('touchstart', function (e) {
    e.preventDefault();
    if (steerTouch !== null) return;
    var t = e.changedTouches[0];
    steerTouch = t.identifier; steerStartX = t.clientX; steerStartVal = steer;
  }, { passive: false });
  zone.addEventListener('touchmove', function (e) {
    e.preventDefault();
    for (var i = 0; i < e.changedTouches.length; i++) {
      var t = e.changedTouches[i];
      if (t.identifier === steerTouch) {
        var rect = zone.getBoundingClientRect();
        var range = Math.max(rect.width * 0.38, 40);
        steer = Math.max(-1, Math.min(1, steerStartVal + (t.clientX - steerStartX) / range));
        if (Math.abs(steer) < 0.04) steer = 0;
        setKnob();
      }
    }
  }, { passive: false });
  function steerEnd(e) {
    for (var i = 0; i < e.changedTouches.length; i++) {
      if (e.changedTouches[i].identifier === steerTouch) { steerTouch = null; steer = 0; setKnob(); }
    }
  }
  zone.addEventListener('touchend', steerEnd);
  zone.addEventListener('touchcancel', steerEnd);

  var mouseDown = false;
  zone.addEventListener('mousedown', function (e) { mouseDown = true; steerStartX = e.clientX; steerStartVal = steer; });
  window.addEventListener('mousemove', function (e) {
    if (!mouseDown) return;
    var rect = zone.getBoundingClientRect();
    steer = Math.max(-1, Math.min(1, steerStartVal + (e.clientX - steerStartX) / Math.max(rect.width * 0.38, 40)));
    setKnob();
  });
  window.addEventListener('mouseup', function () { if (mouseDown) { mouseDown = false; steer = 0; setKnob(); } });

  function bindHold(el, set) {
    var ids = {};
    el.addEventListener('touchstart', function (e) {
      e.preventDefault();
      for (var i = 0; i < e.changedTouches.length; i++) ids[e.changedTouches[i].identifier] = true;
      set(true); el.classList.add('down');
    }, { passive: false });
    function end(e) {
      for (var i = 0; i < e.changedTouches.length; i++) delete ids[e.changedTouches[i].identifier];
      if (Object.keys(ids).length === 0) { set(false); el.classList.remove('down'); }
    }
    el.addEventListener('touchend', end);
    el.addEventListener('touchcancel', end);
    el.addEventListener('mousedown', function () { set(true); el.classList.add('down'); });
    el.addEventListener('mouseup', function () { set(false); el.classList.remove('down'); });
    el.addEventListener('mouseleave', function () { set(false); el.classList.remove('down'); });
  }
  bindHold(gasEl, function (v) { gas = v; });
  bindHold(brakeEl, function (v) { brake = v; });

  driftEl.classList.add('on');
  function toggleDrift(e) { if (e) e.preventDefault(); drift = !drift; driftEl.classList.toggle('on', drift); }
  driftEl.addEventListener('touchstart', toggleDrift, { passive: false });
  driftEl.addEventListener('click', function (e) { if (e.sourceCapabilities && e.sourceCapabilities.firesTouchEvents) return; toggleDrift(); });

  document.getElementById('respawn').addEventListener('click', function () { respawn = true; send(); });
  nameEl.addEventListener('input', function () { nameEdited = true; });
  styleEl.addEventListener('change', function () { styleTouched = true; });
  document.addEventListener('gesturestart', function (e) { e.preventDefault(); });
  connect();
})();
</script>
</body>
</html>
"""#

final class QRPanelController: NSObject, NSWindowDelegate {
    var panel: NSPanel?
    let imageView = NSImageView()
    let urlLabel = NSTextField(labelWithString: "")
    let statusLabel = NSTextField(labelWithString: "Waiting for players…")
    var onStop: (() -> Void)?
    var currentURL = ""

    func show(url: String) {
        currentURL = url
        if panel == nil { build() }
        imageView.image = QRPanelController.qrImage(url, size: 240)
        urlLabel.stringValue = url
        if let p = panel {
            if let screen = NSScreen.main {
                let f = screen.visibleFrame
                p.setFrameOrigin(CGPoint(x: f.maxX - p.frame.width - 24, y: f.maxY - p.frame.height - 24))
            }
            p.orderFrontRegardless()
        }
    }

    func update(status: String, url: String) {
        statusLabel.stringValue = status
        if url != currentURL && !url.isEmpty {
            currentURL = url
            urlLabel.stringValue = url
            imageView.image = QRPanelController.qrImage(url, size: 240)
        }
    }

    func close() { panel?.orderOut(nil) }

    private func build() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 360),
                        styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                        backing: .buffered, defer: false)
        p.title = "Desktop Drift Multiplayer"
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 360))
        imageView.frame = NSRect(x: 20, y: 104, width: 240, height: 240)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.magnificationFilter = .nearest
        imageView.layer?.backgroundColor = NSColor.white.cgColor
        content.addSubview(imageView)

        urlLabel.frame = NSRect(x: 12, y: 74, width: 256, height: 20)
        urlLabel.alignment = .center
        urlLabel.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
        content.addSubview(urlLabel)

        statusLabel.frame = NSRect(x: 12, y: 50, width: 256, height: 18)
        statusLabel.alignment = .center
        statusLabel.textColor = .secondaryLabelColor
        content.addSubview(statusLabel)

        let copy = NSButton(title: "Copy Link", target: self, action: #selector(copyLink))
        copy.bezelStyle = .rounded
        copy.frame = NSRect(x: 28, y: 12, width: 106, height: 30)
        content.addSubview(copy)

        let stop = NSButton(title: "Stop Hosting", target: self, action: #selector(stopHosting))
        stop.bezelStyle = .rounded
        stop.frame = NSRect(x: 146, y: 12, width: 110, height: 30)
        content.addSubview(stop)

        p.contentView = content
        panel = p
    }

    @objc func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentURL, forType: .string)
    }

    @objc func stopHosting() {
        onStop?()
        close()
    }

    static func qrImage(_ text: String, size: CGFloat) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = max(1, floor(size / output.extent.width))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}
