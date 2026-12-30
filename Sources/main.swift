import AppKit
import CoreAudio
import IOKit.hid

// Claude Headset Operator: turns a USB headset's call button into a Wispr Flow and Claude button.
//   Double-press                          start Wispr Flow hands-free dictation
//   Any press while dictating             stop; Wispr Flow pastes the text at the cursor
//   Single press while not dictating      switch to Claude, or from Claude back to the previous app
// It only listens to the headset, so the volume buttons keep working. It needs no special permissions.

setvbuf(stdout, nil, _IONBF, 0)
let stamp = DateFormatter()
stamp.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
func log(_ s: String) { print(stamp.string(from: Date()), s) }

// MARK: Options

let usage = """
Usage: claude-headset-operator [--vendor ID] [--product ID] [--app BUNDLE_ID] [--monitor]
  --vendor ID       USB vendor ID   (default 0x0b0e, Jabra)
  --product ID      USB product ID  (default 0x0302, Evolve 20 MS)
  --app BUNDLE_ID   app a single press switches to (default com.anthropic.claudefordesktop)
  --monitor         only print the signals the headset sends, switch and dictate nothing
"""
func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(2) }
func parseID(_ s: String) -> Int {
    guard let n = s.lowercased().hasPrefix("0x") ? Int(s.dropFirst(2), radix: 16) : Int(s), (0...0xffff).contains(n)
    else { fail("Not a valid USB ID: \(s)") }
    return n
}
var vendorID = 0x0b0e, productID = 0x0302, targetApp = "com.anthropic.claudefordesktop", monitor = false
var arguments = Array(CommandLine.arguments.dropFirst())
func nextValue(_ option: String) -> String {
    guard !arguments.isEmpty else { fail("\(option) needs a value\n\(usage)") }
    return arguments.removeFirst()
}
while !arguments.isEmpty {
    let a = arguments.removeFirst()
    switch a {
    case "--vendor": vendorID = parseID(nextValue(a))
    case "--product": productID = parseID(nextValue(a))
    case "--app": targetApp = nextValue(a)
    case "--monitor": monitor = true
    case "--help", "-h": print(usage); exit(0)
    default: fail("Unknown option: \(a)\n\(usage)")
    }
}

// MARK: Wispr Flow

func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}
/// Wispr Flow uses the microphone only while it records, so this is the real state, not a guess.
func wisprIsRecording() -> Bool {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var list = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return false }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return false }
    return ids.contains { id in
        var running = address(kAudioProcessPropertyIsRunningInput), on: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &running, 0, nil, &n, &on) == noErr, on == 1 else { return false }
        var bundle = address(kAudioProcessPropertyBundleID), name: Unmanaged<CFString>?
        n = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &bundle, 0, nil, &n, &name) == noErr else { return false }
        return (name?.takeRetainedValue() as String? ?? "").hasPrefix("com.electron.wispr-flow")
    }
}
func openWispr(_ action: String) {
    let c = NSWorkspace.OpenConfiguration()
    c.activates = false   // keep the cursor where it is
    NSWorkspace.shared.open(URL(string: "wispr-flow://\(action)")!, configuration: c) { _, e in
        if let e { log("could not reach Wispr Flow: \(e.localizedDescription)") }
    }
}

// MARK: Switching apps

var previousApp: NSRunningApplication?   // last normal app in front that was not the target
func remember(_ app: NSRunningApplication?) {
    if let app, app.activationPolicy == .regular, app.bundleIdentifier != targetApp { previousApp = app }
}
func bringForward(_ url: URL) {
    let c = NSWorkspace.OpenConfiguration()
    c.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: c) { _, e in
        if let e { log("could not switch: \(e.localizedDescription)") }
    }
}
func toggleTargetApp() {
    if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == targetApp {
        guard let app = previousApp, !app.isTerminated, let url = app.bundleURL else { return log("no previous app to return to") }
        log("back to previous app"); bringForward(url)
    } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: targetApp) {
        log("switch to \(targetApp)"); bringForward(url)
    } else { log("\(targetApp) is not installed") }
}

// MARK: Call button

let debounce = 0.8, startGrace = 2.0
var lastAction = Date.distantPast, startedAt = Date.distantPast
func callButton(double: Bool) {
    let now = Date()
    guard now.timeIntervalSince(lastAction) > debounce else { return }
    lastAction = now
    if wisprIsRecording() || now.timeIntervalSince(startedAt) < startGrace {
        startedAt = .distantPast
        log("stop dictation"); openWispr("stop-hands-free")
    } else if double {
        startedAt = now
        log("start dictation"); openWispr("start-hands-free")
    } else { toggleTargetApp() }
}

// MARK: Headset

/// The Evolve 20 reports a double-press (Redial) only after it has been in a call since it got power.
/// So each time it connects, briefly signal a call and end it again. Its call light turns on for a moment.
var ignoreButtonsUntil = Date.distantPast
func prime(_ device: IOHIDDevice, attempt: Int = 1) {
    let match = [kIOHIDElementUsagePageKey: 0x08, kIOHIDElementUsageKey: 0x17] as CFDictionary   // Off-Hook light
    let elements = IOHIDDeviceCopyMatchingElements(device, match, 0) as? [IOHIDElement] ?? []
    guard let offHook = elements.first(where: { IOHIDElementGetType($0) == kIOHIDElementTypeOutput }) else {
        return log("headset has no call signal, double-press may not work")
    }
    func set(_ on: Int) -> IOReturn {
        IOHIDDeviceSetValue(device, offHook, IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, offHook, mach_absolute_time(), on))
    }
    ignoreButtonsUntil = Date() + 2.5
    let result = set(1)
    guard result == kIOReturnSuccess else {
        log(String(format: "could not prepare headset (0x%08x), attempt %d", UInt32(bitPattern: result), attempt))
        if attempt < 5 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { prime(device, attempt: attempt + 1) } }
        return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        log(set(0) == kIOReturnSuccess ? "headset ready" : "could not end the call signal; replug the headset if its light stays on")
    }
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: vendorID, kIOHIDProductIDKey: productID] as CFDictionary)
IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
    log("headset connected")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { prime(device) }
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, _ in log("headset disconnected") }, nil)
IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
    guard IOHIDValueGetLength(value) <= 4 else { return }
    let e = IOHIDValueGetElement(value)
    let page = IOHIDElementGetUsagePage(e), id = IOHIDElementGetUsage(e), n = IOHIDValueGetIntegerValue(value)
    if monitor {
        if id != 0xffffffff { log(String(format: "page=0x%04x usage=0x%02x value=%d", page, id, n)) }
        return
    }
    guard page == 0x0b, n == 1, Date() > ignoreButtonsUntil else { return }   // 0x0b = USB telephony page
    switch id {
    case 0x24: callButton(double: true)    // Redial: the headset's own double-press signal
    case 0x20: callButton(double: false)   // Hook Switch: single press
    default: break
    }
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { log("could not open the headset"); exit(1) }

remember(NSWorkspace.shared.frontmostApplication)
let watcher = NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
    remember($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
}
// `kill -USR1 <pid>` acts like a single press, for testing without the headset.
signal(SIGUSR1, SIG_IGN)
let testPress = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
testPress.setEventHandler { if !monitor { callButton(double: false) } }
testPress.resume()

log(String(format: "listening for headset 0x%04x:0x%04x%@", vendorID, productID, monitor ? " (monitor only)" : ""))
RunLoop.main.run()
