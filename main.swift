import AppKit
import CoreMotion
import QuartzCore
import ApplicationServices
import Carbon

// MARK: - Settings

enum ControlMode: String, CaseIterable {
    case airpodsKeyboard, airpodsOnly, keyboardOnly, autoCruise
    var title: String {
        switch self {
        case .airpodsKeyboard: return "AirPods + Keyboard"
        case .airpodsOnly: return "AirPods Only"
        case .keyboardOnly: return "Keyboard Only"
        case .autoCruise: return "Auto-Cruise Demo"
        }
    }
    var usesAirPods: Bool { self == .airpodsKeyboard || self == .airpodsOnly }
    var usesKeyboard: Bool { self == .airpodsKeyboard || self == .keyboardOnly }
}

enum SpeedPreset: String, CaseIterable {
    case chill, sport, plaid
    var title: String {
        switch self {
        case .chill: return "Chill"
        case .sport: return "Sport"
        case .plaid: return "Plaid"
        }
    }
    var maxSpeed: CGFloat {
        switch self { case .chill: return 170; case .sport: return 330; case .plaid: return 740 }
    }
    var accel: CGFloat {
        switch self { case .chill: return 150; case .sport: return 290; case .plaid: return 720 }
    }
}

enum SizePreset: String, CaseIterable {
    case small, medium, large
    var title: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self { case .small: return 0.72; case .medium: return 1.0; case .large: return 1.45 }
    }
}

enum SteerAxis: String, CaseIterable {
    case roll, yaw
    var title: String { self == .roll ? "Roll (tilt head / case left-right)" : "Yaw (turn head left-right)" }
}

struct CarStyle {
    let name: String
    let body: NSColor
    let bodyDark: NSColor
    let accent: NSColor
    let glass: NSColor
    let stripe: NSColor?
    var modelY: Bool = false
    var sportage: Bool = false
}

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

let carStyles: [CarStyle] = [
    // Exact sampled wrap orange #BE7D30 (median of Peter's swatch).
    CarStyle(name: "Orange Model Y", body: rgb(190.0/255.0, 125.0/255.0, 48.0/255.0), bodyDark: rgb(133.0/255.0, 88.0/255.0, 34.0/255.0),
             accent: rgb(203.0/255.0, 151.0/255.0, 89.0/255.0), glass: rgb(0.06, 0.07, 0.09), stripe: nil, modelY: true),
    CarStyle(name: "Sports Red", body: rgb(0.86, 0.10, 0.12), bodyDark: rgb(0.55, 0.04, 0.06),
             accent: rgb(1.0, 0.35, 0.30), glass: rgb(0.12, 0.16, 0.24), stripe: nil),
    CarStyle(name: "Cyber Silver", body: rgb(0.78, 0.80, 0.83), bodyDark: rgb(0.45, 0.48, 0.52),
             accent: rgb(0.20, 0.95, 1.0), glass: rgb(0.08, 0.10, 0.14), stripe: rgb(0.20, 0.95, 1.0)),
    CarStyle(name: "Rally Blue", body: rgb(0.10, 0.32, 0.80), bodyDark: rgb(0.05, 0.16, 0.48),
             accent: rgb(1.0, 0.80, 0.15), glass: rgb(0.10, 0.14, 0.22), stripe: rgb(0.97, 0.97, 0.97)),
    CarStyle(name: "Drift Yellow", body: rgb(0.98, 0.80, 0.08), bodyDark: rgb(0.70, 0.52, 0.02),
             accent: rgb(0.10, 0.10, 0.10), glass: rgb(0.10, 0.10, 0.12), stripe: rgb(0.10, 0.10, 0.10)),
    CarStyle(name: "Stealth Black", body: rgb(0.13, 0.13, 0.15), bodyDark: rgb(0.04, 0.04, 0.05),
             accent: rgb(0.55, 0.55, 0.60), glass: rgb(0.02, 0.02, 0.03), stripe: rgb(0.30, 0.30, 0.34)),
    // 2024 Kia Sportage (NQ5) in Gravity Gray: dark metallic charcoal.
    CarStyle(name: "Dark Gray Sportage", body: rgb(0.27, 0.28, 0.30), bodyDark: rgb(0.13, 0.14, 0.15),
             accent: rgb(0.52, 0.54, 0.57), glass: rgb(0.05, 0.055, 0.065), stripe: nil, sportage: true),
]

final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard
    var mode: ControlMode {
        get { ControlMode(rawValue: d.string(forKey: "mode") ?? "") ?? .airpodsKeyboard }
        set { d.set(newValue.rawValue, forKey: "mode") }
    }
    var speed: SpeedPreset {
        get {
            // Map legacy saved values: "normal" -> Sport, "fast" -> Plaid.
            switch d.string(forKey: "speed") ?? "" {
            case "chill": return .chill
            case "sport", "normal": return .sport
            case "plaid", "fast": return .plaid
            default: return .sport
            }
        }
        set { d.set(newValue.rawValue, forKey: "speed") }
    }
    var size: SizePreset {
        get { SizePreset(rawValue: d.string(forKey: "size") ?? "") ?? .medium }
        set { d.set(newValue.rawValue, forKey: "size") }
    }
    /// Bump when the default style changes; forces Orange Model Y once, then respects Peter's menu choice.
    /// One-time: turn Drift Mode on for this update so it's noticeable right away.
    func migrateDriftIfNeeded() {
        if d.integer(forKey: "driftSchema") < 1 {
            d.set(true, forKey: "drift")
            d.set(1, forKey: "driftSchema")
        }
    }
    var driftEnabled: Bool {
        get { d.object(forKey: "drift") == nil ? true : d.bool(forKey: "drift") }
        set { d.set(newValue, forKey: "drift") }
    }
    func migrateStyleIfNeeded() {
        if d.integer(forKey: "styleSchema") < 2 {
            d.set(0, forKey: "style")
            d.set(2, forKey: "styleSchema")
        }
    }
    var styleIndex: Int {
        get {
            if d.object(forKey: "style") == nil { return 0 }
            return min(max(d.integer(forKey: "style"), 0), carStyles.count - 1)
        }
        set { d.set(newValue, forKey: "style") }
    }
    var tracksEnabled: Bool {
        get { d.object(forKey: "tracks") == nil ? true : d.bool(forKey: "tracks") }
        set { d.set(newValue, forKey: "tracks") }
    }
    var steerAxis: SteerAxis {
        get { SteerAxis(rawValue: d.string(forKey: "steerAxis") ?? "") ?? .roll }
        set { d.set(newValue.rawValue, forKey: "steerAxis") }
    }
    var invertSteer: Bool {
        get { d.bool(forKey: "invertSteer") }
        set { d.set(newValue, forKey: "invertSteer") }
    }
    var invertThrottle: Bool {
        get { d.bool(forKey: "invertThrottle") }
        set { d.set(newValue, forKey: "invertThrottle") }
    }
}

// MARK: - AirPods motion

final class AirPodsMotion {
    private let manager = CMHeadphoneMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "DeskCar.AirPodsMotion"
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private(set) var steer: CGFloat = 0      // -1 (left) ... +1 (right)
    private(set) var throttle: CGFloat = 0   // -1 (reverse) ... +1 (forward)
    private(set) var streaming = false
    private(set) var lastSampleTime: TimeInterval = 0
    private(set) var errorText: String? = nil
    private(set) var relRoll: Double = 0
    private(set) var relPitch: Double = 0
    private(set) var relYaw: Double = 0

    private var reference: CMAttitude?
    private var recenterRequested = true
    private var filteredSteerIn: Double = 0
    private var filteredPitch: Double = 0
    private var started = false

    var available: Bool { manager.isDeviceMotionAvailable }

    var authorization: CMAuthorizationStatus { CMHeadphoneMotionManager.authorizationStatus() }

    func start() {
        guard !started, manager.isDeviceMotionAvailable else { return }
        started = true
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard let self else { return }
            if let error {
                let msg = error.localizedDescription
                DispatchQueue.main.async { self.errorText = msg; self.streaming = false }
                return
            }
            guard let m = motion else { return }
            let att = m.attitude
            DispatchQueue.main.async { self.ingest(att) }
        }
    }

    func stop() {
        if started { manager.stopDeviceMotionUpdates() }
        started = false
        streaming = false
        steer = 0; throttle = 0
    }

    func recenter() { recenterRequested = true }

    private func ingest(_ att: CMAttitude) {
        errorText = nil
        lastSampleTime = CACurrentMediaTime()
        if reference == nil || recenterRequested {
            reference = att.copy() as? CMAttitude
            recenterRequested = false
            filteredSteerIn = 0; filteredPitch = 0
        }
        guard let rel = att.copy() as? CMAttitude, let ref = reference else { return }
        rel.multiply(byInverseOf: ref)
        relRoll = rel.roll
        relPitch = rel.pitch
        relYaw = rel.yaw
        streaming = true

        let s = Settings.shared
        var steerIn = s.steerAxis == .roll ? rel.roll : rel.yaw
        var pitchIn = rel.pitch
        if s.invertSteer { steerIn = -steerIn }
        if s.invertThrottle { pitchIn = -pitchIn }

        let a = 0.22
        filteredSteerIn += (steerIn - filteredSteerIn) * a
        filteredPitch += (pitchIn - filteredPitch) * a

        // Convention: tilting right -> positive steer input -> turn right.
        // Tilting forward (nose down) -> positive throttle.
        steer = CGFloat(Self.curve(filteredSteerIn, dead: 6.0 * .pi / 180, full: 28.0 * .pi / 180))
        throttle = CGFloat(Self.curve(filteredPitch, dead: 6.0 * .pi / 180, full: 24.0 * .pi / 180))
    }

    /// Dead zone + smooth ramp to ±1.
    static func curve(_ v: Double, dead: Double, full: Double) -> Double {
        let m = abs(v)
        if m <= dead { return 0 }
        let t = min((m - dead) / (full - dead), 1)
        let eased = t * t * (3 - 2 * t)   // smoothstep
        let out = 0.25 * t + 0.75 * eased  // keep some low-end response
        return v < 0 ? -out : out
    }

    /// Called every frame: decay inputs if samples stop arriving.
    func tick() {
        if streaming && CACurrentMediaTime() - lastSampleTime > 1.5 {
            streaming = false
        }
        if !streaming {
            steer *= 0.9; throttle *= 0.9
            if abs(steer) < 0.01 { steer = 0 }
            if abs(throttle) < 0.01 { throttle = 0 }
        }
    }

    var statusText: String {
        if !available { return "AirPods: Motion not available on this Mac" }
        switch authorization {
        case .denied, .restricted: return "AirPods: Motion permission needed"
        default: break
        }
        if let e = errorText { return "AirPods: " + e }
        if streaming { return "AirPods: Connected (streaming)" }
        if authorization == .notDetermined { return "AirPods: Waiting… (motion permission may be requested)" }
        return "AirPods: Waiting… (connect AirPods)"
    }
}

// MARK: - Keyboard

final class KeyboardInput {
    var left = false, right = false, up = false, down = false
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private(set) var active = false

    var trusted: Bool { AXIsProcessTrusted() }

    func start() {
        guard !active else { return }
        active = true
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in
            self?.handle(e)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in
            self?.handle(e)
            return e
        }
    }

    func stop() {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        if let l = localMonitor { NSEvent.removeMonitor(l) }
        globalMonitor = nil; localMonitor = nil
        active = false
        left = false; right = false; up = false; down = false
    }

    func requestTrust() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    private func handle(_ e: NSEvent) {
        // Ignore auto-repeat and typing shortcuts (Cmd/Ctrl/Opt held).
        if e.modifierFlags.intersection([.command, .control, .option]).isEmpty == false { return }
        let pressed = e.type == .keyDown
        if e.type == .keyDown && e.isARepeat { return }
        switch e.keyCode {
        case 123: left = pressed
        case 124: right = pressed
        case 126: up = pressed
        case 125: down = pressed
        default:
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "a": left = pressed
            case "d": right = pressed
            case "w": up = pressed
            case "s": down = pressed
            default: break
            }
        }
    }

    var steer: CGFloat { (right ? 1 : 0) - (left ? 1 : 0) }
    var throttle: CGFloat { (up ? 1 : 0) - (down ? 1 : 0) }

    var statusText: String {
        if trusted { return "Keyboard: Accessibility granted (arrows / WASD)" }
        return "Keyboard: Accessibility permission needed for global keys"
    }
}

// MARK: - Tracks

struct SmokePuff {
    var p: CGPoint
    var t: TimeInterval
    var r0: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    static let lifetime: TimeInterval = 1.1
}

struct TrackPoint {
    var p: CGPoint
    var t: TimeInterval
    var strength: CGFloat   // 0..1 darkness
    var breakBefore: Bool
}

// MARK: - Car simulation

final class CarSim {
    var pos = CGPoint.zero
    var heading: CGFloat = 0          // radians, 0 = facing +x (right)
    var vel = CGVector.zero
    var steerAngle: CGFloat = 0       // visual front wheel angle, radians
    var paused = false
    var braking = false
    var reversing = false

    var tracksL: [TrackPoint] = []
    var tracksR: [TrackPoint] = []
    var smoke: [SmokePuff] = []
    var isDrifting = false
    var slipAngle: CGFloat = 0
    private var smokeClock: CGFloat = 0
    var recenterFlashAt: TimeInterval = -100

    /// Guest (multiplayer) cars: externally controlled, with their own style/speed/drift.
    var isGuest = false
    var externalSteer: CGFloat = 0
    var externalThrottle: CGFloat = 0
    var guestDrift = true
    var guestSpeed: SpeedPreset = .sport
    var styleIndex = 0
    var label: String? = nil
    var fadeAlpha: CGFloat = 1

    var screens: [CGRect] = []
    var union: CGRect = .zero

    private var cruiseTime: CGFloat = 0
    private var lastTime: TimeInterval = CACurrentMediaTime()
    private var lastTrackPos: CGPoint? = nil

    let baseLength: CGFloat = 48
    let baseWidth: CGFloat = 26

    var scale: CGFloat { Settings.shared.size.scale }
    var length: CGFloat { baseLength * scale }
    var width: CGFloat { baseWidth * scale }

    var forwardSpeed: CGFloat { vel.dx * cos(heading) + vel.dy * sin(heading) }
    var speed: CGFloat { hypot(vel.dx, vel.dy) }

    func updateScreens() {
        screens = NSScreen.screens.map { $0.frame }
        union = screens.reduce(CGRect.null) { $0.union($1) }
        if union.isNull { union = CGRect(x: 0, y: 0, width: 1440, height: 900) }
        if !isInside(pos, margin: length * 0.3) { resetToCenter() }
    }

    func resetToCenter() {
        let main = NSScreen.main?.frame ?? union
        pos = CGPoint(x: main.midX, y: main.midY)
        heading = 0
        vel = .zero
        steerAngle = 0
        lastTrackPos = nil
    }

    func clearTracks() {
        tracksL.removeAll(); tracksR.removeAll()
        lastTrackPos = nil
    }

    func isInside(_ p: CGPoint, margin: CGFloat) -> Bool {
        for s in screens {
            let r = s.insetBy(dx: min(margin, s.width / 3), dy: min(margin, s.height / 3))
            if r.contains(p) { return true }
        }
        return false
    }

    func nearestInside(_ p: CGPoint, margin: CGFloat) -> CGPoint {
        var best = p
        var bestD = CGFloat.greatestFiniteMagnitude
        for s in screens {
            let r = s.insetBy(dx: min(margin, s.width / 3), dy: min(margin, s.height / 3))
            let c = CGPoint(x: min(max(p.x, r.minX + 1), r.maxX - 1), y: min(max(p.y, r.minY + 1), r.maxY - 1))
            let dd = hypot(c.x - p.x, c.y - p.y)
            if dd < bestD { bestD = dd; best = c }
        }
        return best
    }

    func step(airpods: AirPodsMotion, keyboard: KeyboardInput) {
        stepInternal(airpods: airpods, keyboard: keyboard)
    }

    func stepGuest(paused: Bool) {
        stepInternal(airpods: nil, keyboard: nil, forcePaused: paused)
    }

    private func stepInternal(airpods: AirPodsMotion?, keyboard: KeyboardInput?, forcePaused: Bool = false) {
        let now = CACurrentMediaTime()
        var dt = CGFloat(now - lastTime)
        lastTime = now
        if dt <= 0 || dt > 0.1 { dt = 1.0 / 60.0 }
        airpods?.tick()
        guard !paused && !forcePaused else { return }

        let settings = Settings.shared
        var steerIn: CGFloat = 0
        var throttleIn: CGFloat = 0

        if isGuest {
            steerIn = externalSteer
            throttleIn = externalThrottle
        } else {
        switch settings.mode {
        case .airpodsKeyboard:
            steerIn = (airpods?.steer ?? 0) + (keyboard?.steer ?? 0)
            throttleIn = (airpods?.throttle ?? 0) + (keyboard?.throttle ?? 0)
        case .airpodsOnly:
            steerIn = airpods?.steer ?? 0
            throttleIn = airpods?.throttle ?? 0
        case .keyboardOnly:
            steerIn = keyboard?.steer ?? 0
            throttleIn = keyboard?.throttle ?? 0
        case .autoCruise:
            cruiseTime += dt
            let t = cruiseTime
            steerIn = 0.55 * sin(t * 0.55) + 0.30 * sin(t * 1.37 + 1.0) + 0.15 * sin(t * 0.23)
            throttleIn = 0.75 + 0.2 * sin(t * 0.31)
            // If close to an edge ahead, steer harder to turn away.
            let look = CGPoint(x: pos.x + cos(heading) * 140 * scale, y: pos.y + sin(heading) * 140 * scale)
            if !isInside(look, margin: length * 0.3) {
                let target = nearestInside(CGPoint(x: union.midX, y: union.midY), margin: 0)
                let want = atan2(target.y - pos.y, target.x - pos.x)
                var diff = want - heading
                while diff > .pi { diff -= 2 * .pi }
                while diff < -.pi { diff += 2 * .pi }
                steerIn = diff > 0 ? 1 : -1
            }
        }
        }
        steerIn = min(max(steerIn, -1), 1)
        throttleIn = min(max(throttleIn, -1), 1)

        let speedPreset = isGuest ? guestSpeed : settings.speed
        let maxSpeed = speedPreset.maxSpeed * (0.8 + 0.2 * scale)
        let accel = speedPreset.accel

        // Steering: smooth the wheel angle.
        let maxWheel: CGFloat = 0.55
        let targetWheel = steerIn * maxWheel
        steerAngle += (targetWheel - steerAngle) * min(1, dt * 10)

        var vf = forwardSpeed
        // left-perpendicular
        let lx = -sin(heading), ly = cos(heading)
        var vl = vel.dx * lx + vel.dy * ly

        braking = false
        reversing = false
        if throttleIn > 0.02 {
            if vf < -5 { braking = true; vf += throttleIn * accel * 1.8 * dt }
            else { vf += throttleIn * accel * dt }
        } else if throttleIn < -0.02 {
            if vf > 5 { braking = true; vf += throttleIn * accel * 1.8 * dt }
            else { reversing = true; vf += throttleIn * accel * 0.6 * dt }
        } else {
            // coasting friction
            vf *= exp(-dt * 0.9)
            if abs(vf) < 1.5 { vf = 0 }
        }
        vf = min(max(vf, -maxSpeed * 0.45), maxSpeed)

        // Speed-dependent steering (bicycle model-ish), less twitchy at very high speed.
        let wheelBase = length * 0.62
        let driftOn = isGuest ? guestDrift : settings.driftEnabled
        let sharp = abs(steerAngle) / maxWheel
        let fast = min(abs(vf) / max(maxSpeed, 1), 1)

        // Slip angle before this frame's yaw change (velocity direction vs heading).
        func slip() -> CGFloat {
            guard speed > 8 else { return 0 }
            var a = atan2(vel.dy, vel.dx) - heading
            while a > .pi { a -= 2 * .pi }
            while a < -.pi { a += 2 * .pi }
            // Ignore reversing (velocity opposite heading).
            if abs(a) > .pi / 2 { return 0 }
            return a
        }

        var yawRate = vf / wheelBase * tan(steerAngle) * (1.0 / (1.0 + abs(vf) / (maxSpeed * 1.6)))
        if driftOn {
            // Snappier turn-in.
            yawRate *= 1.35
            // Once sliding, the rear keeps rotating a bit; counter-steer (steer opposite the slip) cancels it.
            let sl = slip()
            if abs(sl) > 0.06 && abs(vf) > 30 {
                let counter = steerAngle * sl > 0   // steer left (+) vs slip to the left (+)
                let sustain: CGFloat = counter ? 0.25 : 1.0
                yawRate += sl * 2.4 * sustain * min(abs(vf) / maxSpeed, 1)
            }
        }
        heading += yawRate * dt
        while heading > .pi { heading -= 2 * .pi }
        while heading < -.pi { heading += 2 * .pi }

        // Lateral grip. World velocity is kept; heading changed, so re-decompose in the new frame.
        let nlx0 = -sin(heading), nly0 = cos(heading)
        vl = vel.dx * nlx0 + vel.dy * nly0
        if driftOn && sharp > 0.55 && fast > 0.35 && throttleIn > 0.1 {
            // Kick the tail out: push the rear sideways opposite the turn.
            vl -= steerAngle / maxWheel * abs(vf) * 2.2 * dt
        }
        var vf2 = vel.dx * cos(heading) + vel.dy * sin(heading)
        // Keep the throttle-adjusted forward speed (engine acts along the heading).
        vf2 += (vf - vf2) * min(1, dt * 12)

        var grip: CGFloat
        if driftOn {
            let sliding = abs(vl) > 18 || (sharp > 0.55 && fast > 0.35)
            grip = sliding ? 1.35 : 4.2
            // Letting off the throttle settles the slide.
            if throttleIn < 0.05 { grip += 2.2 }
            if throttleIn < -0.05 { grip += 1.5 }
        } else {
            grip = 11.0
        }
        vl *= exp(-dt * grip)

        let nlx = -sin(heading), nly = cos(heading)
        vel = CGVector(dx: cos(heading) * vf2 + nlx * vl, dy: sin(heading) * vf2 + nly * vl)

        slipAngle = slip()
        isDrifting = driftOn ? (abs(slipAngle) > 0.16 && speed > 45) : (sharp > 0.85 && fast > 0.6 && speed > 60)
        let drifting = isDrifting

        var next = CGPoint(x: pos.x + vel.dx * dt, y: pos.y + vel.dy * dt)
        let margin = length * 0.30
        if !isInside(next, margin: margin) {
            let bounce: CGFloat = 0.45
            let tryX = CGPoint(x: next.x, y: pos.y)
            let tryY = CGPoint(x: pos.x, y: next.y)
            var bounced = false
            if !isInside(tryX, margin: margin) { vel.dx = -vel.dx * bounce; next.x = pos.x; bounced = true }
            if !isInside(tryY, margin: margin) { vel.dy = -vel.dy * bounce; next.y = pos.y; bounced = true }
            if !isInside(next, margin: margin) {
                if !bounced { vel.dx = -vel.dx * bounce; vel.dy = -vel.dy * bounce }
                next = pos
            }
            if !isInside(next, margin: margin) { next = nearestInside(next, margin: margin) }
            // Face roughly along new velocity after bounce if moving.
            if speed > 20 {
                let vh = atan2(vel.dy, vel.dx)
                var diff = vh - heading
                while diff > .pi { diff -= 2 * .pi }
                while diff < -.pi { diff += 2 * .pi }
                if abs(diff) < .pi / 2 { heading += diff * 0.5 }
            }
        }
        pos = next

        // Tire smoke while drifting.
        smokeClock += dt
        if isDrifting && smokeClock > 0.035 {
            smokeClock = 0
            let (l, r) = rearWheelPositions()
            for p in [l, r] {
                smoke.append(SmokePuff(p: p, t: now, r0: 3.2 * scale, vx: -vel.dx * 0.08, vy: -vel.dy * 0.08))
            }
            if smoke.count > 260 { smoke.removeFirst(smoke.count - 260) }
        }
        smoke.removeAll { now - $0.t > SmokePuff.lifetime }

        recordTracks(now: now, drifting: drifting)
        fadeTracks(now: now)
    }

    func rearWheelPositions() -> (CGPoint, CGPoint) {
        let back = -length * 0.30
        let side = width * 0.40
        let fx = cos(heading), fy = sin(heading)
        let lx = -sin(heading), ly = cos(heading)
        let l = CGPoint(x: pos.x + fx * back + lx * side, y: pos.y + fy * back + ly * side)
        let r = CGPoint(x: pos.x + fx * back - lx * side, y: pos.y + fy * back - ly * side)
        return (l, r)
    }

    private func recordTracks(now: TimeInterval, drifting: Bool) {
        guard Settings.shared.tracksEnabled, speed > 12 else { lastTrackPos = nil; return }
        if let lp = lastTrackPos, hypot(pos.x - lp.x, pos.y - lp.y) < 3 * scale { return }
        let jump = lastTrackPos == nil || hypot(pos.x - lastTrackPos!.x, pos.y - lastTrackPos!.y) > 60
        lastTrackPos = pos
        let (l, r) = rearWheelPositions()
        let strength: CGFloat = drifting ? 1.0 : 0.35
        tracksL.append(TrackPoint(p: l, t: now, strength: strength, breakBefore: jump))
        tracksR.append(TrackPoint(p: r, t: now, strength: strength, breakBefore: jump))
        if tracksL.count > 1400 { tracksL.removeFirst(tracksL.count - 1400) }
        if tracksR.count > 1400 { tracksR.removeFirst(tracksR.count - 1400) }
    }

    static let trackLifetime: TimeInterval = 7.0

    func fadeLeftovers() {
        let now = CACurrentMediaTime()
        fadeTracks(now: now)
        smoke.removeAll { now - $0.t > SmokePuff.lifetime }
    }

    private func fadeTracks(now: TimeInterval) {
        if let f = tracksL.first, now - f.t > CarSim.trackLifetime {
            tracksL.removeAll { now - $0.t > CarSim.trackLifetime }
        }
        if let f = tracksR.first, now - f.t > CarSim.trackLifetime {
            tracksR.removeAll { now - $0.t > CarSim.trackLifetime }
        }
    }
}

// MARK: - Overlay view

final class OverlayView: NSView {
    let sim: CarSim
    let screenFrame: CGRect
    var guests: () -> [CarSim] = { [] }
    var fadingGuests: () -> [CarSim] = { [] }

    init(sim: CarSim, screenFrame: CGRect) {
        self.sim = sim
        self.screenFrame = screenFrame
        super.init(frame: CGRect(origin: .zero, size: screenFrame.size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)
        ctx.translateBy(x: -screenFrame.origin.x, y: -screenFrame.origin.y)
        let now = CACurrentMediaTime()
        let all = [sim] + guests()
        let faded = fadingGuests()
        for car in all + faded {
            ctx.saveGState()
            ctx.setAlpha(car.fadeAlpha)
            drawSmoke(ctx, now: now, car: car)
            if Settings.shared.tracksEnabled {
                drawTracks(ctx, car.tracksL, now: now, car: car)
                drawTracks(ctx, car.tracksR, now: now, car: car)
            }
            ctx.restoreGState()
        }
        for car in all {
            drawCar(ctx, car: car)
            if let label = car.label { drawLabel(ctx, car: car, label: label) }
        }
        drawRecenterFlash(ctx, now: now)
    }

    private func drawLabel(_ ctx: CGContext, car: CarSim, label: String) {
        let text = String(label.prefix(12))
        let fontSize = max(9, 10 * car.scale)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let padX: CGFloat = 6, padY: CGFloat = 2
        let w = size.width + padX * 2, h = size.height + padY * 2
        let offset = car.length * 0.55 + h * 0.6
        let cx = car.pos.x, cy = car.pos.y + offset
        let rect = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
        ctx.saveGState()
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.42).cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
        ctx.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        str.draw(at: CGPoint(x: rect.minX + padX, y: rect.minY + padY))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    private func drawRecenterFlash(_ ctx: CGContext, now: TimeInterval) {
        let age = now - sim.recenterFlashAt
        guard age >= 0 && age < 0.5 else { return }
        let f = CGFloat(age / 0.5)
        let base = 22 * sim.scale
        let radius = base * (0.6 + f * 1.3)
        let alpha = 0.75 * (1 - f)
        ctx.saveGState()
        ctx.setLineWidth(max(2.2 * sim.scale * (1 - f * 0.5), 1))
        ctx.setStrokeColor(rgb(203.0/255.0, 151.0/255.0, 89.0/255.0, alpha).cgColor)
        ctx.strokeEllipse(in: CGRect(x: sim.pos.x - radius, y: sim.pos.y - radius, width: radius * 2, height: radius * 2))
        let r2 = radius * 0.72
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(alpha * 0.8).cgColor)
        ctx.strokeEllipse(in: CGRect(x: sim.pos.x - r2, y: sim.pos.y - r2, width: r2 * 2, height: r2 * 2))
        ctx.restoreGState()
    }

    private func drawSmoke(_ ctx: CGContext, now: TimeInterval, car: CarSim) {
        guard !car.smoke.isEmpty else { return }
        ctx.saveGState()
        for s in car.smoke {
            let age = CGFloat(now - s.t)
            let life = CGFloat(SmokePuff.lifetime)
            if age < 0 || age > life { continue }
            let f = age / life
            let r = s.r0 * (1 + f * 2.4)
            let c = CGPoint(x: s.p.x + s.vx * age, y: s.p.y + s.vy * age)
            let alpha = 0.34 * (1 - f) * (1 - f)
            let colors = [NSColor.white.withAlphaComponent(alpha).cgColor, NSColor(white: 0.85, alpha: 0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
            }
        }
        ctx.restoreGState()
    }

    private func drawTracks(_ ctx: CGContext, _ pts: [TrackPoint], now: TimeInterval, car: CarSim) {
        guard pts.count > 1 else { return }
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineWidth(max(2.6 * car.scale, 1.6))
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            if b.breakBefore { continue }
            let age = now - b.t
            let fade = CGFloat(max(0, 1 - age / CarSim.trackLifetime))
            if fade <= 0 { continue }
            let alpha = fade * fade * (b.strength >= 1 ? 0.78 : 0.45) * min(b.strength, 1)
            ctx.setLineWidth(b.strength >= 1 ? max(3.6 * car.scale, 2.2) : max(2.2 * car.scale, 1.4))
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(alpha).cgColor)
            ctx.beginPath()
            ctx.move(to: a.p)
            ctx.addLine(to: b.p)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func drawCar(_ ctx: CGContext, car: CarSim) {
        let style = carStyles[min(max(car.styleIndex, 0), carStyles.count - 1)]
        ctx.saveGState()
        ctx.translateBy(x: car.pos.x, y: car.pos.y)
        ctx.rotate(by: car.heading)
        // Model coordinates: length 64, body width 26 (ratio ~2.46:1, matching the real Model Y).
        let k = car.scale * 0.80
        ctx.scaleBy(x: k, y: k)

        let movingForward = car.forwardSpeed > 6
        if style.sportage {
            drawSportage(ctx, car: car, style: style, movingForward: movingForward)
            ctx.restoreGState()
            return
        }
        let orange = style.modelY

        // Keep the body close to the sampled wrap orange #BE7D30; only subtle sheen and edge shading.
        let body = style.body
        let sheen: NSColor = orange ? rgb(200.0/255.0, 139.0/255.0, 66.0/255.0) : blend(style.body, .white, 0.12)
        let edge: NSColor = orange ? rgb(160.0/255.0, 102.0/255.0, 36.0/255.0) : blend(style.body, .black, 0.16)
        let deep: NSColor = orange ? rgb(112.0/255.0, 70.0/255.0, 24.0/255.0) : blend(style.bodyDark, .black, 0.25)

        // Headlight beams from the swept lamps.
        if movingForward {
            for side: CGFloat in [1, -1] {
                let y0 = side * 8.6
                let cone = CGMutablePath()
                cone.move(to: CGPoint(x: 30, y: y0 - 1.5))
                cone.addLine(to: CGPoint(x: 30, y: y0 + 1.5))
                cone.addLine(to: CGPoint(x: 112, y: y0 + side * 5 + 17))
                cone.addLine(to: CGPoint(x: 112, y: y0 + side * 5 - 17))
                cone.closeSubpath()
                ctx.saveGState()
                ctx.addPath(cone)
                ctx.clip()
                let colors = [rgb(0.93, 0.96, 1.0, 0.36).cgColor, rgb(0.93, 0.96, 1.0, 0.0).cgColor] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: 30, y: 0), end: CGPoint(x: 112, y: 0), options: [])
                }
                ctx.restoreGState()
            }
        }

        let bodyPath = modelYBody()

        // Soft drop shadow.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1.8, height: -3.4), blur: 9, color: NSColor.black.withAlphaComponent(0.5).cgColor)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.addPath(bodyPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Tire slivers peeking out at the arches (from directly above, a Model Y's wheels are mostly hidden).
        // Front pair angles with steering.
        for front in [true, false] {
            for side: CGFloat in [1, -1] {
                ctx.saveGState()
                ctx.translateBy(x: front ? 19.0 : -18.6, y: side * 12.2)
                if front { ctx.rotate(by: car.steerAngle) }
                ctx.setFillColor(rgb(0.05, 0.05, 0.055).cgColor)
                ctx.addPath(roundedRect(CGRect(x: -5.6, y: -1.5, width: 11.2, height: 3.0), 1.2))
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // Body fill: base orange with gentle edge shading.
        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()
        let bodyColors = [edge.cgColor, body.cgColor, body.cgColor, sheen.cgColor, body.cgColor, edge.cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bodyColors, locations: [0.0, 0.14, 0.36, 0.62, 0.86, 1.0]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 13.2), end: CGPoint(x: 0, y: -13.2), options: [])
        }
        if let stripe = style.stripe {
            ctx.setFillColor(stripe.withAlphaComponent(0.9).cgColor)
            ctx.fill(CGRect(x: -32, y: 9.8, width: 64, height: 1.2))
            ctx.fill(CGRect(x: -32, y: -11.0, width: 64, height: 1.2))
        }
        ctx.restoreGState()

        ctx.setStrokeColor(deep.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(0.6)
        ctx.addPath(bodyPath)
        ctx.strokePath()

        // Hood: sculpted lines running from the windshield base toward the nose corners, plus a faint center line.
        ctx.setLineWidth(0.5)
        ctx.setStrokeColor(deep.withAlphaComponent(0.55).cgColor)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 15.0, y: side * 7.6))
            ctx.addCurve(to: CGPoint(x: 29.6, y: side * 6.2), control1: CGPoint(x: 21, y: side * 8.2), control2: CGPoint(x: 26.5, y: side * 7.6))
        }
        ctx.strokePath()
        ctx.setStrokeColor(sheen.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(0.45)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 15.2, y: side * 6.9))
            ctx.addCurve(to: CGPoint(x: 29.2, y: side * 5.6), control1: CGPoint(x: 21, y: side * 7.5), control2: CGPoint(x: 26.5, y: side * 7.0))
        }
        ctx.strokePath()

        // Teardrop greenhouse: wide windshield tapering back to the narrower rear liftgate glass.
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: 15.2, y: 0))
        // windshield leading edge (front), slightly bowed forward
        glass.addCurve(to: CGPoint(x: 11.6, y: 8.3), control1: CGPoint(x: 15.6, y: 4.6), control2: CGPoint(x: 14.2, y: 7.8))
        // left roof rail tapering rearward
        glass.addCurve(to: CGPoint(x: -17.5, y: 7.0), control1: CGPoint(x: 2.0, y: 8.6), control2: CGPoint(x: -9.0, y: 8.0))
        glass.addCurve(to: CGPoint(x: -26.6, y: 4.4), control1: CGPoint(x: -22.0, y: 6.5), control2: CGPoint(x: -25.2, y: 5.8))
        // rounded rear glass
        glass.addQuadCurve(to: CGPoint(x: -26.6, y: -4.4), control: CGPoint(x: -28.6, y: 0))
        glass.addCurve(to: CGPoint(x: -17.5, y: -7.0), control1: CGPoint(x: -25.2, y: -5.8), control2: CGPoint(x: -22.0, y: -6.5))
        glass.addCurve(to: CGPoint(x: 11.6, y: -8.3), control1: CGPoint(x: -9.0, y: -8.0), control2: CGPoint(x: 2.0, y: -8.6))
        glass.addCurve(to: CGPoint(x: 15.2, y: 0), control1: CGPoint(x: 14.2, y: -7.8), control2: CGPoint(x: 15.6, y: -4.6))
        glass.closeSubpath()

        // Black trim surround.
        ctx.setStrokeColor(rgb(0.025, 0.025, 0.03).cgColor)
        ctx.setLineWidth(1.5)
        ctx.addPath(glass)
        ctx.strokePath()

        ctx.saveGState()
        ctx.addPath(glass)
        ctx.clip()
        let glassColors = [rgb(0.15, 0.17, 0.20).cgColor, rgb(0.06, 0.07, 0.085).cgColor, rgb(0.025, 0.03, 0.04).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glassColors, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 9), end: CGPoint(x: 0, y: -9), options: [])
        }
        // Windshield is slightly lighter than the roof glass.
        ctx.setFillColor(rgb(0.20, 0.24, 0.28, 0.35).cgColor)
        ctx.fill(CGRect(x: 8.4, y: -9, width: 8, height: 18))

        // Reflection streaks along the glass.
        ctx.setFillColor(rgb(0.80, 0.86, 0.95, 0.16).cgColor)
        let refl = CGMutablePath()
        refl.move(to: CGPoint(x: 12.5, y: 2.2))
        refl.addCurve(to: CGPoint(x: -22.0, y: 1.2), control1: CGPoint(x: 2, y: 3.0), control2: CGPoint(x: -12, y: 2.4))
        refl.addLine(to: CGPoint(x: -22.0, y: 2.6))
        refl.addCurve(to: CGPoint(x: 12.5, y: 3.8), control1: CGPoint(x: -12, y: 3.8), control2: CGPoint(x: 2, y: 4.4))
        refl.closeSubpath()
        ctx.addPath(refl)
        ctx.fillPath()

        // Windshield base (dark cowl line).
        ctx.setStrokeColor(rgb(0.0, 0.0, 0.0, 0.55).cgColor)
        ctx.setLineWidth(0.7)
        ctx.move(to: CGPoint(x: 8.6, y: -8.2))
        ctx.addQuadCurve(to: CGPoint(x: 8.6, y: 8.2), control: CGPoint(x: 10.2, y: 0))
        ctx.strokePath()

        // Thin pillars: A at windshield sides, B, C.
        ctx.setStrokeColor(rgb(0.01, 0.01, 0.015, 0.85).cgColor)
        ctx.setLineWidth(0.8)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 12.6, y: side * 8.2))
            ctx.addLine(to: CGPoint(x: 8.8, y: side * 7.4))
        }
        for x: CGFloat in [-1.5, -11.0] {
            ctx.move(to: CGPoint(x: x + 0.4, y: -8.4))
            ctx.addLine(to: CGPoint(x: x - 0.4, y: 8.4))
        }
        ctx.strokePath()
        // Seam between roof glass and rear liftgate glass.
        ctx.setStrokeColor(rgb(0, 0, 0, 0.6).cgColor)
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: -18.2, y: -7.0))
        ctx.addQuadCurve(to: CGPoint(x: -18.2, y: 7.0), control: CGPoint(x: -19.4, y: 0))
        ctx.strokePath()
        ctx.restoreGState()

        // Roof rails: thin dark lines just outside the glass along the sides.
        ctx.setStrokeColor(rgb(0.05, 0.05, 0.05, 0.45).cgColor)
        ctx.setLineWidth(0.45)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 9.5, y: side * 8.9))
            ctx.addCurve(to: CGPoint(x: -18.0, y: side * 7.6), control1: CGPoint(x: 1, y: side * 9.1), control2: CGPoint(x: -10, y: side * 8.5))
        }
        ctx.strokePath()

        // Side mirrors at the base of the A-pillars: body-colored caps.
        for side: CGFloat in [1, -1] {
            let base = side * 12.0
            ctx.setFillColor(rgb(0.04, 0.04, 0.045).cgColor)
            ctx.fill(CGRect(x: 9.6, y: side > 0 ? base - 0.4 : base - 0.6, width: 1.8, height: 1.0))
            let cap = CGRect(x: 8.4, y: side > 0 ? base + 0.2 : base - 2.6, width: 4.6, height: 2.4)
            ctx.setFillColor(body.cgColor)
            ctx.fillEllipse(in: cap)
            ctx.setStrokeColor(deep.cgColor)
            ctx.setLineWidth(0.4)
            ctx.strokeEllipse(in: cap)
        }

        // Swept-back LED headlights wrapping the front corners.
        for side: CGFloat in [1, -1] {
            let lamp = CGMutablePath()
            lamp.move(to: CGPoint(x: 30.6, y: side * 5.0))
            lamp.addQuadCurve(to: CGPoint(x: 25.0, y: side * 10.2), control: CGPoint(x: 29.4, y: side * 9.0))
            lamp.addLine(to: CGPoint(x: 24.0, y: side * 9.2))
            lamp.addQuadCurve(to: CGPoint(x: 29.4, y: side * 4.6), control: CGPoint(x: 28.0, y: side * 8.2))
            lamp.closeSubpath()
            ctx.saveGState()
            if movingForward { ctx.setShadow(offset: .zero, blur: 4, color: rgb(0.85, 0.93, 1, 0.9).cgColor) }
            ctx.setFillColor((movingForward ? rgb(0.96, 0.98, 1.0) : rgb(0.80, 0.84, 0.88)).cgColor)
            ctx.addPath(lamp)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Subtle rear decklid / ducktail crease.
        ctx.setStrokeColor(deep.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: -28.6, y: -6.0))
        ctx.addQuadCurve(to: CGPoint(x: -28.6, y: 6.0), control: CGPoint(x: -30.4, y: 0))
        ctx.strokePath()

        // Wraparound tail lights at the rear corners.
        let tailBright = car.braking || car.reversing
        for side: CGFloat in [1, -1] {
            let t = CGMutablePath()
            t.move(to: CGPoint(x: -30.8, y: side * 4.2))
            t.addQuadCurve(to: CGPoint(x: -26.4, y: side * 9.6), control: CGPoint(x: -30.0, y: side * 8.2))
            t.addLine(to: CGPoint(x: -25.4, y: side * 8.8))
            t.addQuadCurve(to: CGPoint(x: -29.6, y: side * 4.0), control: CGPoint(x: -28.8, y: side * 7.6))
            t.closeSubpath()
            ctx.saveGState()
            if tailBright { ctx.setShadow(offset: .zero, blur: 5, color: rgb(1, 0.1, 0.05, 0.95).cgColor) }
            ctx.setFillColor((tailBright ? rgb(1.0, 0.10, 0.06) : rgb(0.66, 0.06, 0.05)).cgColor)
            ctx.addPath(t)
            ctx.fillPath()
            ctx.restoreGState()
        }
        if car.reversing {
            ctx.setFillColor(rgb(1, 1, 1, 0.95).cgColor)
            ctx.fill(CGRect(x: -30.6, y: -1.0, width: 1.5, height: 2.0))
        }

        ctx.restoreGState()
    }

    private func blend(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let ca = a.usingColorSpace(.sRGB) ?? a
        let cb = b.usingColorSpace(.sRGB) ?? b
        return NSColor(srgbRed: ca.redComponent + (cb.redComponent - ca.redComponent) * t,
                       green: ca.greenComponent + (cb.greenComponent - ca.greenComponent) * t,
                       blue: ca.blueComponent + (cb.blueComponent - ca.blueComponent) * t,
                       alpha: 1)
    }

    /// Top-down 2024 Kia Sportage (NQ5) traced from the overhead blueprint: compact hood,
    /// long cabin, nearly parallel sides, and a fuller squared tailgate.
    private func drawSportage(_ ctx: CGContext, car: CarSim, style: CarStyle, movingForward: Bool) {
        let body = style.body
        let sheen = blend(style.body, .white, 0.16)
        let edge = blend(style.body, .black, 0.22)
        let deep = blend(style.bodyDark, .black, 0.28)
        let bodyPath = sportageBody()

        if movingForward {
            for side: CGFloat in [1, -1] {
                let y0 = side * 9.2
                let cone = CGMutablePath()
                cone.move(to: CGPoint(x: 29.4, y: y0 - 1.6))
                cone.addLine(to: CGPoint(x: 29.4, y: y0 + 1.6))
                cone.addLine(to: CGPoint(x: 110, y: y0 + side * 4 + 16))
                cone.addLine(to: CGPoint(x: 110, y: y0 + side * 4 - 16))
                cone.closeSubpath()
                ctx.saveGState()
                ctx.addPath(cone)
                ctx.clip()
                let colors = [rgb(0.93, 0.96, 1.0, 0.34).cgColor, rgb(0.93, 0.96, 1.0, 0.0).cgColor] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: 29.4, y: 0), end: CGPoint(x: 110, y: 0), options: [])
                }
                ctx.restoreGState()
            }
        }

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1.8, height: -3.4), blur: 9, color: NSColor.black.withAlphaComponent(0.5).cgColor)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.addPath(bodyPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Compact-SUV tires sit a little farther out than the Model Y.
        for front in [true, false] {
            for side: CGFloat in [1, -1] {
                ctx.saveGState()
                ctx.translateBy(x: front ? 18.4 : -19.2, y: side * 12.8)
                if front { ctx.rotate(by: car.steerAngle) }
                ctx.setFillColor(rgb(0.05, 0.05, 0.055).cgColor)
                ctx.addPath(roundedRect(CGRect(x: -5.8, y: -1.7, width: 11.6, height: 3.3), 1.2))
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()
        let bodyColors = [edge.cgColor, body.cgColor, sheen.cgColor, body.cgColor, edge.cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bodyColors, locations: [0.0, 0.18, 0.50, 0.82, 1.0]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 13.8), end: CGPoint(x: 0, y: -13.8), options: [])
        }
        ctx.restoreGState()

        ctx.setStrokeColor(deep.withAlphaComponent(0.95).cgColor)
        ctx.setLineWidth(0.65)
        ctx.addPath(bodyPath)
        ctx.strokePath()

        // Dark upper nose / grille edge across the front.
        ctx.setFillColor(rgb(0.06, 0.06, 0.07, 0.92).cgColor)
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: 30.6, y: 0))
        nose.addCurve(to: CGPoint(x: 26.8, y: 8.4), control1: CGPoint(x: 30.8, y: 4.2), control2: CGPoint(x: 29.2, y: 7.4))
        nose.addLine(to: CGPoint(x: 25.4, y: 7.6))
        nose.addCurve(to: CGPoint(x: 28.8, y: 0), control1: CGPoint(x: 27.6, y: 6.4), control2: CGPoint(x: 28.8, y: 3.2))
        nose.addCurve(to: CGPoint(x: 25.4, y: -7.6), control1: CGPoint(x: 28.8, y: -3.2), control2: CGPoint(x: 27.6, y: -6.4))
        nose.addLine(to: CGPoint(x: 26.8, y: -8.4))
        nose.addCurve(to: CGPoint(x: 30.6, y: 0), control1: CGPoint(x: 29.2, y: -7.4), control2: CGPoint(x: 30.8, y: -4.2))
        nose.closeSubpath()
        ctx.addPath(nose)
        ctx.fillPath()

        // Compact sculpted hood with two character lines.
        ctx.setStrokeColor(deep.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.5)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 16.4, y: side * 7.4))
            ctx.addCurve(to: CGPoint(x: 28.2, y: side * 6.0), control1: CGPoint(x: 21.0, y: side * 8.0), control2: CGPoint(x: 25.4, y: side * 7.2))
        }
        ctx.strokePath()
        ctx.setStrokeColor(sheen.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.4)
        ctx.move(to: CGPoint(x: 17.2, y: 0))
        ctx.addLine(to: CGPoint(x: 28.6, y: 0))
        ctx.strokePath()

        // Long cabin glass with a dark panoramic dual-pane sunroof.
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: 16.0, y: 0))
        glass.addCurve(to: CGPoint(x: 12.2, y: 8.6), control1: CGPoint(x: 16.4, y: 4.4), control2: CGPoint(x: 14.8, y: 8.0))
        glass.addCurve(to: CGPoint(x: -20.8, y: 8.2), control1: CGPoint(x: 2.0, y: 9.0), control2: CGPoint(x: -10.0, y: 8.8))
        glass.addCurve(to: CGPoint(x: -27.4, y: 5.6), control1: CGPoint(x: -24.2, y: 7.8), control2: CGPoint(x: -26.4, y: 6.8))
        glass.addQuadCurve(to: CGPoint(x: -27.4, y: -5.6), control: CGPoint(x: -29.2, y: 0))
        glass.addCurve(to: CGPoint(x: -20.8, y: -8.2), control1: CGPoint(x: -26.4, y: -6.8), control2: CGPoint(x: -24.2, y: -7.8))
        glass.addCurve(to: CGPoint(x: 12.2, y: -8.6), control1: CGPoint(x: -10.0, y: -8.8), control2: CGPoint(x: 2.0, y: -9.0))
        glass.addCurve(to: CGPoint(x: 16.0, y: 0), control1: CGPoint(x: 14.8, y: -8.0), control2: CGPoint(x: 16.4, y: -4.4))
        glass.closeSubpath()

        ctx.setStrokeColor(rgb(0.03, 0.03, 0.035).cgColor)
        ctx.setLineWidth(1.45)
        ctx.addPath(glass)
        ctx.strokePath()

        ctx.saveGState()
        ctx.addPath(glass)
        ctx.clip()
        let glassColors = [rgb(0.14, 0.15, 0.17).cgColor, rgb(0.05, 0.055, 0.065).cgColor, rgb(0.02, 0.022, 0.028).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glassColors, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 9), end: CGPoint(x: 0, y: -9), options: [])
        }
        // Windshield is a touch lighter than the roof glass.
        ctx.setFillColor(rgb(0.22, 0.24, 0.27, 0.32).cgColor)
        ctx.fill(CGRect(x: 9.0, y: -8.6, width: 7.4, height: 17.2))

        // Dual-pane panoramic roof: two dark rectangles split by a body-colored bar.
        ctx.setFillColor(rgb(0.03, 0.032, 0.038, 0.92).cgColor)
        ctx.fill(CGRect(x: -6.6, y: -6.3, width: 12.4, height: 12.6))
        ctx.fill(CGRect(x: -19.6, y: -6.1, width: 11.4, height: 12.2))
        ctx.setFillColor(body.withAlphaComponent(0.95).cgColor)
        ctx.fill(CGRect(x: -7.6, y: -6.5, width: 1.3, height: 13.0))
        ctx.setStrokeColor(rgb(0.18, 0.19, 0.21, 0.7).cgColor)
        ctx.setLineWidth(0.35)
        ctx.stroke(CGRect(x: -6.6, y: -6.3, width: 12.4, height: 12.6))
        ctx.stroke(CGRect(x: -19.6, y: -6.1, width: 11.4, height: 12.2))

        ctx.setFillColor(rgb(0.78, 0.84, 0.92, 0.12).cgColor)
        ctx.fill(CGRect(x: 10.4, y: 2.0, width: 4.2, height: 1.1))

        // Pillars and the curved rear window under the spoiler.
        ctx.setStrokeColor(rgb(0.02, 0.02, 0.025, 0.85).cgColor)
        ctx.setLineWidth(0.75)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 13.0, y: side * 8.4))
            ctx.addLine(to: CGPoint(x: 9.2, y: side * 7.5))
        }
        for x: CGFloat in [-0.4, -12.4] {
            ctx.move(to: CGPoint(x: x + 0.35, y: -8.3))
            ctx.addLine(to: CGPoint(x: x - 0.35, y: 8.3))
        }
        ctx.strokePath()
        ctx.restoreGState()

        // Roof spoiler overhang at the squared tailgate.
        ctx.setFillColor(deep.cgColor)
        let spoiler = CGMutablePath()
        spoiler.move(to: CGPoint(x: -27.6, y: 8.0))
        spoiler.addQuadCurve(to: CGPoint(x: -27.6, y: -8.0), control: CGPoint(x: -31.4, y: 0))
        spoiler.addLine(to: CGPoint(x: -29.4, y: -7.2))
        spoiler.addQuadCurve(to: CGPoint(x: -29.4, y: 7.2), control: CGPoint(x: -32.6, y: 0))
        spoiler.closeSubpath()
        ctx.addPath(spoiler)
        ctx.fillPath()

        // Longitudinal roof rails.
        ctx.setStrokeColor(rgb(0.08, 0.08, 0.09, 0.85).cgColor)
        ctx.setLineWidth(0.7)
        for side: CGFloat in [1, -1] {
            ctx.move(to: CGPoint(x: 10.6, y: side * 9.3))
            ctx.addCurve(to: CGPoint(x: -21.4, y: side * 8.8), control1: CGPoint(x: 1.0, y: side * 9.6), control2: CGPoint(x: -12.0, y: side * 9.4))
        }
        ctx.strokePath()

        // Centered rear shark-fin antenna.
        ctx.setFillColor(rgb(0.08, 0.08, 0.09).cgColor)
        let fin = CGMutablePath()
        fin.move(to: CGPoint(x: -20.2, y: 0))
        fin.addLine(to: CGPoint(x: -23.6, y: 1.15))
        fin.addLine(to: CGPoint(x: -24.4, y: 0))
        fin.addLine(to: CGPoint(x: -23.6, y: -1.15))
        fin.closeSubpath()
        ctx.addPath(fin)
        ctx.fillPath()

        // Prominent side mirrors near the A-pillars.
        for side: CGFloat in [1, -1] {
            let base = side * 12.6
            ctx.setFillColor(rgb(0.05, 0.05, 0.055).cgColor)
            ctx.fill(CGRect(x: 10.0, y: side > 0 ? base - 0.35 : base - 0.7, width: 2.0, height: 1.15))
            let cap = CGRect(x: 8.2, y: side > 0 ? base + 0.15 : base - 2.9, width: 5.2, height: 2.7)
            ctx.setFillColor(body.cgColor)
            ctx.fillEllipse(in: cap)
            ctx.setStrokeColor(deep.cgColor)
            ctx.setLineWidth(0.4)
            ctx.strokeEllipse(in: cap)
        }

        // Signature boomerang LED DRLs wrapping the front corners.
        for side: CGFloat in [1, -1] {
            let lamp = CGMutablePath()
            lamp.move(to: CGPoint(x: 30.2, y: side * 3.4))
            lamp.addLine(to: CGPoint(x: 29.4, y: side * 7.6))
            lamp.addQuadCurve(to: CGPoint(x: 24.6, y: side * 11.4), control: CGPoint(x: 28.6, y: side * 10.6))
            lamp.addLine(to: CGPoint(x: 23.6, y: side * 10.2))
            lamp.addQuadCurve(to: CGPoint(x: 27.8, y: side * 6.8), control: CGPoint(x: 26.8, y: side * 9.4))
            lamp.addLine(to: CGPoint(x: 28.6, y: side * 3.2))
            lamp.closeSubpath()
            ctx.saveGState()
            if movingForward { ctx.setShadow(offset: .zero, blur: 4.2, color: rgb(0.88, 0.94, 1, 0.95).cgColor) }
            ctx.setFillColor((movingForward ? rgb(0.97, 0.98, 1.0) : rgb(0.82, 0.86, 0.90)).cgColor)
            ctx.addPath(lamp)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Wraparound red LED taillights; brighten while braking or reversing.
        let tailBright = car.braking || car.reversing
        for side: CGFloat in [1, -1] {
            let t = CGMutablePath()
            t.move(to: CGPoint(x: -31.4, y: side * 4.0))
            t.addQuadCurve(to: CGPoint(x: -26.8, y: side * 11.0), control: CGPoint(x: -30.8, y: side * 9.4))
            t.addLine(to: CGPoint(x: -25.4, y: side * 10.0))
            t.addQuadCurve(to: CGPoint(x: -29.8, y: side * 3.6), control: CGPoint(x: -28.8, y: side * 8.4))
            t.closeSubpath()
            ctx.saveGState()
            if tailBright { ctx.setShadow(offset: .zero, blur: 5, color: rgb(1, 0.1, 0.05, 0.95).cgColor) }
            ctx.setFillColor((tailBright ? rgb(1.0, 0.10, 0.06) : rgb(0.62, 0.05, 0.05)).cgColor)
            ctx.addPath(t)
            ctx.fillPath()
            ctx.restoreGState()
        }
        if car.reversing {
            ctx.setFillColor(rgb(1, 1, 1, 0.95).cgColor)
            ctx.fill(CGRect(x: -31.2, y: -1.0, width: 1.5, height: 2.0))
        }
    }

    private func sportageBody() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 31.0, y: 0))
        // Angular front corner, then a compact hood into the front fender.
        p.addCurve(to: CGPoint(x: 25.6, y: 11.6), control1: CGPoint(x: 31.2, y: 5.6), control2: CGPoint(x: 29.0, y: 10.4))
        p.addCurve(to: CGPoint(x: 16.4, y: 13.5), control1: CGPoint(x: 22.4, y: 12.8), control2: CGPoint(x: 19.2, y: 13.4))
        // Nearly parallel SUV sides with a fuller rear haunch.
        p.addCurve(to: CGPoint(x: -18.6, y: 13.8), control1: CGPoint(x: 6.0, y: 13.7), control2: CGPoint(x: -8.0, y: 13.8))
        p.addCurve(to: CGPoint(x: -28.8, y: 12.0), control1: CGPoint(x: -23.6, y: 13.8), control2: CGPoint(x: -27.0, y: 13.2))
        // Squared tailgate with a small corner radius.
        p.addCurve(to: CGPoint(x: -32.0, y: 6.4), control1: CGPoint(x: -30.6, y: 10.8), control2: CGPoint(x: -31.8, y: 8.6))
        p.addLine(to: CGPoint(x: -32.4, y: 0))
        p.addLine(to: CGPoint(x: -32.0, y: -6.4))
        p.addCurve(to: CGPoint(x: -28.8, y: -12.0), control1: CGPoint(x: -31.8, y: -8.6), control2: CGPoint(x: -30.6, y: -10.8))
        p.addCurve(to: CGPoint(x: -18.6, y: -13.8), control1: CGPoint(x: -27.0, y: -13.2), control2: CGPoint(x: -23.6, y: -13.8))
        p.addCurve(to: CGPoint(x: 16.4, y: -13.5), control1: CGPoint(x: -8.0, y: -13.8), control2: CGPoint(x: 6.0, y: -13.7))
        p.addCurve(to: CGPoint(x: 25.6, y: -11.6), control1: CGPoint(x: 19.2, y: -13.4), control2: CGPoint(x: 22.4, y: -12.8))
        p.addCurve(to: CGPoint(x: 31.0, y: 0), control1: CGPoint(x: 29.0, y: -10.4), control2: CGPoint(x: 31.2, y: -5.6))
        p.closeSubpath()
        return p
    }

    /// Top-down Model Y outline traced from overhead references: broad rounded nose, nearly parallel sides,
    /// slightly flared rear haunches, rounded rear.
    private func modelYBody() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 31.8, y: 0))
        // Nose to left front corner.
        p.addCurve(to: CGPoint(x: 22.0, y: 11.4), control1: CGPoint(x: 31.8, y: 6.8), control2: CGPoint(x: 28.0, y: 10.8))
        // Left side, gently widening toward the rear haunch.
        p.addCurve(to: CGPoint(x: -16.0, y: 12.9), control1: CGPoint(x: 10.0, y: 12.2), control2: CGPoint(x: -6.0, y: 12.6))
        // Rear haunch into rounded rear corner.
        p.addCurve(to: CGPoint(x: -29.0, y: 8.6), control1: CGPoint(x: -22.5, y: 13.0), control2: CGPoint(x: -27.0, y: 11.8))
        // Rounded rear bumper.
        p.addCurve(to: CGPoint(x: -32.0, y: 0), control1: CGPoint(x: -31.0, y: 6.2), control2: CGPoint(x: -32.0, y: 3.6))
        p.addCurve(to: CGPoint(x: -29.0, y: -8.6), control1: CGPoint(x: -32.0, y: -3.6), control2: CGPoint(x: -31.0, y: -6.2))
        p.addCurve(to: CGPoint(x: -16.0, y: -12.9), control1: CGPoint(x: -27.0, y: -11.8), control2: CGPoint(x: -22.5, y: -13.0))
        p.addCurve(to: CGPoint(x: 22.0, y: -11.4), control1: CGPoint(x: -6.0, y: -12.6), control2: CGPoint(x: 10.0, y: -12.2))
        p.addCurve(to: CGPoint(x: 31.8, y: 0), control1: CGPoint(x: 28.0, y: -10.8), control2: CGPoint(x: 31.8, y: -6.8))
        p.closeSubpath()
        return p
    }

}

// MARK: - Overlay window

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let sim = CarSim()
    let multiplayer = MultiplayerServer()
    let qrPanel = QRPanelController()
    var multiplayerStatusItem: NSMenuItem!
    var multiplayerQRItem: NSMenuItem!
    var stopMultiplayerItem: NSMenuItem!
    var spawnedGuests = Set<UUID>()
    let airpods = AirPodsMotion()
    let keyboard = KeyboardInput()
    var statusItem: NSStatusItem!
    var overlays: [OverlayWindow] = []
    var timer: Timer?

    let airpodsStatusItem = NSMenuItem(title: "AirPods: Waiting…", action: nil, keyEquivalent: "")
    let keyboardStatusItem = NSMenuItem(title: "Keyboard: …", action: nil, keyEquivalent: "")
    var modeItems: [ControlMode: NSMenuItem] = [:]
    var styleItems: [NSMenuItem] = []
    var speedItems: [SpeedPreset: NSMenuItem] = [:]
    var sizeItems: [SizePreset: NSMenuItem] = [:]
    var axisItems: [SteerAxis: NSMenuItem] = [:]
    var tracksItem: NSMenuItem!
    var driftItem: NSMenuItem!
    var pauseItem: NSMenuItem!
    var invertSteerItem: NSMenuItem!
    var invertThrottleItem: NSMenuItem!
    var demoItem: NSMenuItem!
    var accessItem: NSMenuItem!
    var updateItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Settings.shared.migrateStyleIfNeeded()
        Settings.shared.migrateDriftIfNeeded()
        setupStatusItem()
        rebuildOverlays()
        sim.resetToCenter()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        airpods.start()
        updateKeyboardMonitor()
        multiplayer.onChange = { [weak self] in self?.refreshMultiplayerUI() }
        qrPanel.onStop = { [weak self] in self?.stopMultiplayer() }
        if CommandLine.arguments.contains("--host-multiplayer") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showMultiplayerQR() }
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showMultiplayerQR), name: Notification.Name("com.peternau.deskcar.host"), object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(stopMultiplayer), name: Notification.Name("com.peternau.deskcar.stophost"), object: nil)
        registerRecenterHotKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            Updater.shared.checkSilently()
        }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.frame() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc func screensChanged() {
        rebuildOverlays()
        sim.updateScreens()
    }

    func rebuildOverlays() {
        for w in overlays { w.orderOut(nil); w.close() }
        overlays.removeAll()
        sim.screens = NSScreen.screens.map { $0.frame }
        for screen in NSScreen.screens {
            let w = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.level = .floating
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            w.isMovable = false
            w.hidesOnDeactivate = false
            w.animationBehavior = .none
            let v = OverlayView(sim: sim, screenFrame: screen.frame)
            v.guests = { [weak self] in self?.guestCars() ?? [] }
            v.fadingGuests = { [weak self] in self?.multiplayer.fading ?? [] }
            w.contentView = v
            w.setFrame(screen.frame, display: false)
            w.orderFrontRegardless()
            overlays.append(w)
        }
    }

    var frameCount = 0
    func frame() {
        frameCount += 1
        sim.styleIndex = Settings.shared.styleIndex
        sim.step(airpods: airpods, keyboard: keyboard)
        stepGuests()
        for w in overlays {
            guard let v = w.contentView as? OverlayView else { continue }
            // Only redraw screens near the car or with tracks; cheap enough to redraw all.
            v.needsDisplay = true
        }
        if statusItem.menu?.highlightedItem != nil || frameCount % 30 == 0 { refreshStatus() }
    }

    func guestCars() -> [CarSim] {
        multiplayer.guests.values.sorted { $0.slot < $1.slot }.map { $0.car }
    }

    func stepGuests() {
        multiplayer.checkTimeouts()
        multiplayer.updateFades()
        let guests = multiplayer.guests.values.sorted { $0.slot < $1.slot }
        let main = NSScreen.main?.frame ?? sim.union
        for g in guests {
            let car = g.car
            car.screens = sim.screens
            car.union = sim.union
            if !spawnedGuests.contains(g.id) {
                spawnedGuests.insert(g.id)
                let offset = CGFloat(g.slot - 2) * 70 * car.scale
                car.pos = CGPoint(x: main.midX + 80 * car.scale + offset, y: main.midY - 60 * car.scale)
                if !car.isInside(car.pos, margin: car.length * 0.3) { car.pos = CGPoint(x: main.midX, y: main.midY - 70) }
                car.heading = 0
                car.vel = .zero
            }
            if g.respawnPending {
                g.respawnPending = false
                car.pos = CGPoint(x: main.midX, y: main.midY - 60 * car.scale)
                car.heading = 0
                car.vel = .zero
                car.steerAngle = 0
            }
            car.stepGuest(paused: sim.paused)
        }
        spawnedGuests = spawnedGuests.filter { multiplayer.guests[$0] != nil }
        resolveCollisions([sim] + guests.map { $0.car })
    }

    func resolveCollisions(_ cars: [CarSim]) {
        guard cars.count > 1 else { return }
        for i in 0..<cars.count {
            for j in (i + 1)..<cars.count {
                let a = cars[i], b = cars[j]
                var dx = b.pos.x - a.pos.x
                var dy = b.pos.y - a.pos.y
                var dist = hypot(dx, dy)
                let radius = (a.length + b.length) * 0.36
                if dist >= radius { continue }
                if dist < 0.01 { dx = 1; dy = 0; dist = 1 }
                let nx = dx / dist, ny = dy / dist
                let overlap = radius - dist
                a.pos.x -= nx * overlap * 0.5
                a.pos.y -= ny * overlap * 0.5
                b.pos.x += nx * overlap * 0.5
                b.pos.y += ny * overlap * 0.5
                let rvx = b.vel.dx - a.vel.dx
                let rvy = b.vel.dy - a.vel.dy
                let rel = rvx * nx + rvy * ny
                if rel < 0 {
                    let restitution: CGFloat = 0.55
                    let impulse = -(1 + restitution) * rel / 2
                    a.vel.dx -= impulse * nx
                    a.vel.dy -= impulse * ny
                    b.vel.dx += impulse * nx
                    b.vel.dy += impulse * ny
                }
            }
        }
    }

    @objc func showMultiplayerQR() {
        multiplayer.start()
        qrPanel.show(url: multiplayer.urlString)
        refreshMultiplayerUI()
    }

    @objc func stopMultiplayer() {
        multiplayer.stop()
        qrPanel.close()
        refreshMultiplayerUI()
    }

    func refreshMultiplayerUI() {
        guard multiplayerStatusItem != nil else { return }
        let n = multiplayer.guestCount
        if multiplayer.running {
            multiplayerStatusItem.title = "Multiplayer: Hosting (\(n) guest\(n == 1 ? "" : "s"))"
            multiplayerStatusItem.isHidden = false
            stopMultiplayerItem.isHidden = false
            let status = n == 0 ? "Waiting for players…" : "\(n) player\(n == 1 ? "" : "s") driving"
            qrPanel.update(status: status, url: multiplayer.urlString)
        } else {
            multiplayerStatusItem.isHidden = true
            stopMultiplayerItem.isHidden = true
        }
    }

    func updateKeyboardMonitor() {
        if Settings.shared.mode.usesKeyboard { keyboard.start() } else { keyboard.stop() }
    }

    // MARK: Menu

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            let img = NSImage(systemSymbolName: "car.side.fill", accessibilityDescription: "Desktop Drift")
                ?? NSImage(systemSymbolName: "car.fill", accessibilityDescription: "Desktop Drift")
            img?.isTemplate = true
            b.image = img
            b.toolTip = "Desktop Drift"
        }
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        airpodsStatusItem.isEnabled = false
        menu.addItem(airpodsStatusItem)
        keyboardStatusItem.isEnabled = false
        menu.addItem(keyboardStatusItem)
        menu.addItem(.separator())

        let modeMenu = NSMenu()
        modeMenu.autoenablesItems = false
        for m in ControlMode.allCases {
            let it = NSMenuItem(title: m.title, action: #selector(selectMode(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = m.rawValue
            modeMenu.addItem(it)
            modeItems[m] = it
        }
        let modeRoot = NSMenuItem(title: "Control Mode", action: nil, keyEquivalent: "")
        modeRoot.submenu = modeMenu
        menu.addItem(modeRoot)

        demoItem = NSMenuItem(title: "Demo Auto-Cruise", action: #selector(toggleDemo), keyEquivalent: "")
        demoItem.target = self
        menu.addItem(demoItem)

        let recenter = NSMenuItem(title: "Recenter AirPods", action: #selector(recenterAirPods), keyEquivalent: "r")
        recenter.keyEquivalentModifierMask = [.control, .option]
        recenter.target = self
        menu.addItem(recenter)

        let airpodsMenu = NSMenu()
        airpodsMenu.autoenablesItems = false
        for ax in SteerAxis.allCases {
            let it = NSMenuItem(title: ax.title, action: #selector(selectAxis(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = ax.rawValue
            airpodsMenu.addItem(it)
            axisItems[ax] = it
        }
        airpodsMenu.addItem(.separator())
        invertSteerItem = NSMenuItem(title: "Invert Steering", action: #selector(toggleInvertSteer), keyEquivalent: "")
        invertSteerItem.target = self
        airpodsMenu.addItem(invertSteerItem)
        invertThrottleItem = NSMenuItem(title: "Invert Throttle", action: #selector(toggleInvertThrottle), keyEquivalent: "")
        invertThrottleItem.target = self
        airpodsMenu.addItem(invertThrottleItem)
        let airpodsRoot = NSMenuItem(title: "AirPods Steering", action: nil, keyEquivalent: "")
        airpodsRoot.submenu = airpodsMenu
        menu.addItem(airpodsRoot)

        accessItem = NSMenuItem(title: "Allow Keyboard Access…", action: #selector(requestAccessibility), keyEquivalent: "")
        accessItem.target = self
        menu.addItem(accessItem)

        menu.addItem(.separator())

        let styleMenu = NSMenu()
        styleMenu.autoenablesItems = false
        for (i, s) in carStyles.enumerated() {
            let it = NSMenuItem(title: s.name, action: #selector(selectStyle(_:)), keyEquivalent: "")
            it.target = self
            it.tag = i
            it.image = swatch(s.body)
            styleMenu.addItem(it)
            styleItems.append(it)
        }
        let styleRoot = NSMenuItem(title: "Car Style", action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let speedMenu = NSMenu()
        speedMenu.autoenablesItems = false
        for s in SpeedPreset.allCases {
            let it = NSMenuItem(title: s.title, action: #selector(selectSpeed(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = s.rawValue
            speedMenu.addItem(it)
            speedItems[s] = it
        }
        let speedRoot = NSMenuItem(title: "Speed", action: nil, keyEquivalent: "")
        speedRoot.submenu = speedMenu
        menu.addItem(speedRoot)

        let sizeMenu = NSMenu()
        sizeMenu.autoenablesItems = false
        for s in SizePreset.allCases {
            let it = NSMenuItem(title: s.title, action: #selector(selectSize(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = s.rawValue
            sizeMenu.addItem(it)
            sizeItems[s] = it
        }
        let sizeRoot = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeRoot.submenu = sizeMenu
        menu.addItem(sizeRoot)

        menu.addItem(.separator())
        driftItem = NSMenuItem(title: "Drift Mode", action: #selector(toggleDrift), keyEquivalent: "")
        driftItem.target = self
        menu.addItem(driftItem)
        tracksItem = NSMenuItem(title: "Tire Tracks", action: #selector(toggleTracks), keyEquivalent: "")
        tracksItem.target = self
        menu.addItem(tracksItem)
        let clear = NSMenuItem(title: "Clear Tracks", action: #selector(clearTracks), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)

        menu.addItem(.separator())
        let reset = NSMenuItem(title: "Reset Car to Center", action: #selector(resetCar), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)
        pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())
        multiplayerStatusItem = NSMenuItem(title: "Multiplayer: Hosting (0 guests)", action: nil, keyEquivalent: "")
        multiplayerStatusItem.isEnabled = false
        multiplayerStatusItem.isHidden = true
        menu.addItem(multiplayerStatusItem)
        multiplayerQRItem = NSMenuItem(title: "Multiplayer QR Code…", action: #selector(showMultiplayerQR), keyEquivalent: "")
        multiplayerQRItem.target = self
        menu.addItem(multiplayerQRItem)
        stopMultiplayerItem = NSMenuItem(title: "Stop Multiplayer", action: #selector(stopMultiplayer), keyEquivalent: "")
        stopMultiplayerItem.target = self
        stopMultiplayerItem.isHidden = true
        menu.addItem(stopMultiplayerItem)

        menu.addItem(.separator())
        updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        Updater.shared.menuItem = updateItem

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Desktop Drift", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        refreshChecks()
    }

    func swatch(_ c: NSColor) -> NSImage {
        let img = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            c.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            NSColor.black.withAlphaComponent(0.3).setStroke()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).stroke()
            return true
        }
        return img
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshStatus()
        refreshChecks()
        Updater.shared.refreshMenuTitle()
    }

    func refreshStatus() {
        airpodsStatusItem.title = airpods.statusText
        keyboardStatusItem.title = Settings.shared.mode.usesKeyboard ? keyboard.statusText : "Keyboard: Off (current control mode)"
    }

    func refreshChecks() {
        let s = Settings.shared
        for (m, it) in modeItems { it.state = (m == s.mode) ? .on : .off }
        for (i, it) in styleItems.enumerated() { it.state = (i == s.styleIndex) ? .on : .off }
        for (p, it) in speedItems { it.state = (p == s.speed) ? .on : .off }
        for (p, it) in sizeItems { it.state = (p == s.size) ? .on : .off }
        for (a, it) in axisItems { it.state = (a == s.steerAxis) ? .on : .off }
        tracksItem.state = s.tracksEnabled ? .on : .off
        driftItem.state = s.driftEnabled ? .on : .off
        invertSteerItem.state = s.invertSteer ? .on : .off
        invertThrottleItem.state = s.invertThrottle ? .on : .off
        demoItem.state = s.mode == .autoCruise ? .on : .off
        pauseItem.title = sim.paused ? "Resume" : "Pause"
        accessItem.isHidden = keyboard.trusted
    }

    @objc func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = ControlMode(rawValue: raw) else { return }
        if m != .autoCruise { lastNonDemoMode = m }
        Settings.shared.mode = m
        updateKeyboardMonitor()
        refreshChecks()
    }
    var lastNonDemoMode: ControlMode = .airpodsKeyboard

    @objc func toggleDemo() {
        if Settings.shared.mode == .autoCruise {
            Settings.shared.mode = lastNonDemoMode == .autoCruise ? .airpodsKeyboard : lastNonDemoMode
        } else {
            lastNonDemoMode = Settings.shared.mode
            Settings.shared.mode = .autoCruise
        }
        updateKeyboardMonitor()
        refreshChecks()
    }

    @objc func recenterAirPods() {
        airpods.recenter()
        sim.recenterFlashAt = CACurrentMediaTime()
    }

    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?

    /// Global ⌃⌥R recenter hotkey via Carbon; works without Accessibility permission and never steals focus.
    func registerRecenterHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { (_, _, userData) -> OSStatus in
            guard let userData else { return noErr }
            let me = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.recenterAirPods() }
            return noErr
        }, 1, &spec, selfPtr, &hotKeyHandler)
        let hotKeyID = EventHotKeyID(signature: OSType(0x44434152), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey), hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr { NSLog("DeskCar: could not register ⌃⌥R hotkey (status \(status))") }
    }
    @objc func selectAxis(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let a = SteerAxis(rawValue: raw) { Settings.shared.steerAxis = a }
        refreshChecks()
    }
    @objc func toggleInvertSteer() { Settings.shared.invertSteer.toggle(); refreshChecks() }
    @objc func toggleInvertThrottle() { Settings.shared.invertThrottle.toggle(); refreshChecks() }
    @objc func requestAccessibility() { keyboard.requestTrust() }
    @objc func selectStyle(_ sender: NSMenuItem) { Settings.shared.styleIndex = sender.tag; refreshChecks() }
    @objc func selectSpeed(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let p = SpeedPreset(rawValue: raw) { Settings.shared.speed = p }
        refreshChecks()
    }
    @objc func selectSize(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let p = SizePreset(rawValue: raw) { Settings.shared.size = p }
        refreshChecks()
    }
    @objc func toggleDrift() { Settings.shared.driftEnabled.toggle(); refreshChecks() }
    @objc func toggleTracks() {
        Settings.shared.tracksEnabled.toggle()
        if !Settings.shared.tracksEnabled { sim.clearTracks() }
        refreshChecks()
    }
    @objc func clearTracks() { sim.clearTracks() }
    @objc func resetCar() { sim.resetToCenter() }
    @objc func togglePause() { sim.paused.toggle(); refreshChecks() }
    @objc func checkForUpdates() { Updater.shared.checkFromMenu() }
    @objc func quitApp() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        airpods.stop()
        keyboard.stop()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
