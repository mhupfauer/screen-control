// mac-screen: look at and control this Mac's main display. See README.md.
// All coordinates are screen points with the origin at the top left.
import AppKit
import Carbon.HIToolbox
import Vision

let usage = """
mac-screen shot FILE [X Y W H]    screenshot; 1 image pixel = 1 screen point (add X Y for a region)
mac-screen zoom FILE X Y W H      region at full resolution, for reading only (not click coordinates)
mac-screen windows                visible windows: app, x y w h, title
mac-screen click|dclick|rclick X Y
mac-screen move X Y | drag X1 Y1 X2 Y2
mac-screen scroll X Y DY [DX]     lines; positive DY scrolls down
mac-screen type TEXT              newline = Return, tab = Tab
mac-screen key COMBO [COUNT]      e.g. return, esc, cmd+s, cmd+shift+z, down 5
mac-screen click|dclick|rclick|key ... --dialog
                              answer an open macOS security dialog (key: named keys only, e.g. return, esc)
mac-screen preview FILE [X Y] picture of the open security dialog, with the click position marked
mac-screen describe [X Y]     text of the open security dialog and the button at X Y (read by OCR)
mac-screen arm [X Y]          describe, for the confirmation hook only
mac-screen pos | release          pointer position | give the lock back early
"""
let dialogFlag = CommandLine.arguments.last == "--dialog"
let a = Array(CommandLine.arguments.dropFirst().dropLast(dialogFlag ? 1 : 0))
func die(_ s: String, _ code: Int32 = 2) -> Never {
  FileHandle.standardError.write(("mac-screen: " + s + "\n").data(using: .utf8)!); exit(code)
}
func num(_ i: Int) -> Double {
  guard i < a.count, let v = Double(a[i]), v.isFinite, abs(v) < 100_000 else { die("argument \(i) must be a number\n" + usage) }
  return v
}
let display = CGDisplayBounds(CGMainDisplayID())
func point(_ i: Int) -> CGPoint {
  let p = CGPoint(x: num(i), y: num(i + 1))
  guard display.contains(p) else { die("\(Int(p.x)),\(Int(p.y)) is outside the \(Int(display.width))x\(Int(display.height)) screen") }
  return p
}

// MARK: lock: one Claude session at a time, until it exits or is idle for 2 minutes
let lockPath = NSHomeDirectory() + "/.local/state/screen-control.lock"
func parent(_ pid: pid_t) -> pid_t {
  var i = proc_bsdinfo(); let n = Int32(MemoryLayout<proc_bsdinfo>.size)
  return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, n) == n ? pid_t(i.pbi_ppid) : 0
}
func exe(_ pid: pid_t) -> String {
  var b = [CChar](repeating: 0, count: 4096)
  return proc_pidpath(pid, &b, 4096) > 0 ? String(cString: b) : ""
}
func owner() -> pid_t {   // nearest claude process above us, else the calling shell
  var p = getppid()
  while p > 1 { if exe(p).hasSuffix("/claude") { return p }; p = parent(p) }
  return getppid()
}
func lock(release: Bool = false) {
  try? FileManager.default.createDirectory(atPath: (lockPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
  let fd = open(lockPath, O_RDWR | O_CREAT, 0o600)
  guard fd >= 0, flock(fd, LOCK_EX) == 0 else { die("cannot open \(lockPath)") }   // flock is held until we exit
  var st = stat(); fstat(fd, &st)
  var b = [UInt8](repeating: 0, count: 32); let n = max(0, read(fd, &b, 32))
  let held = pid_t(String(decoding: b[0..<n], as: UTF8.self)) ?? 0, me = owner()
  let age = Int(time(nil)) - st.st_mtimespec.tv_sec
  if held > 0, held != me, kill(held, 0) == 0, age < 120 {
    die("in use by another session (pid \(held), last action \(age)s ago); try again later", 3)
  }
  ftruncate(fd, 0); lseek(fd, 0, SEEK_SET)
  if !release { let s = "\(me)"; _ = s.withCString { write(fd, $0, strlen($0)) } }
}

func touchLock() { utimes(lockPath, nil) }   // a long action must not leave an expired lock

// MARK: macOS security dialogs: only with an explicit --dialog, and never typing text
func onScreen() -> [[String: Any]] {
  CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
}
var screenLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }
func securityDialog() -> (name: String, frame: CGRect, id: Int)? {
  let known = ["SecurityAgent", "UserNotificationCenter", "coreautha", "CoreServicesUIAgent", "universalAccessAuthWarn", "CoreLocationAgent"]
  for w in onScreen() {
    guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
          let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { continue }
    let name = (exe(pid) as NSString).lastPathComponent
    if known.contains(name) { return (name, r, w[kCGWindowNumber as String] as? Int ?? 0) }
  }
  return nil
}
// The confirmation hook runs `arm` while it asks the user. Without that, or if another dialog has
// taken its place since, --dialog does nothing: a missing hook must not mean "no confirmation needed".
let armPath = NSHomeDirectory() + "/.local/state/screen-control.armed"
func useApproval(_ p: CGPoint?) {
  let armed = (try? String(contentsOfFile: armPath, encoding: .utf8))?.split(separator: " ").map(String.init) ?? []
  guard let d = securityDialog() else { die("no macOS security dialog is open", 5) }
  guard armed.first == "\(d.id)" else { die("this dialog has not been confirmed by the user (is confirm-dialog-hook.py registered?)", 6) }
  if let p = p {
    guard d.frame.contains(p) else { die("\(Int(p.x)),\(Int(p.y)) is outside the dialog", 6) }
    if armed.count == 3, armed[1] != "\(p.x)" || armed[2] != "\(p.y)" { die("the user confirmed a different position", 6) }
  }
  try? FileManager.default.removeItem(atPath: armPath)   // one confirmation, one action
}
func refuseSecurityDialogs() {
  if screenLocked { die("the screen is locked", 4) }
  if let d = securityDialog() {
    die("a macOS system dialog is open (\(d.name)); take a shot, then answer it with click or key and --dialog. Typing text is not possible until it is closed", 4)
  }
}
func prepareInput(_ p: CGPoint? = nil) {
  guard CGPreflightPostEventAccess() else { die("no macOS Accessibility permission for this session") }
  if screenLocked { die("the screen is locked", 4) }
  lock(); if dialogFlag { useApproval(p) } else { refuseSecurityDialogs() }
}

// MARK: mouse
let src = CGEventSource(stateID: .hidSystemState)
func mouse(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left, _ n: Int64 = 1) {
  let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: b)!
  e.flags = []; e.setIntegerValueField(.mouseEventClickState, value: n)
  e.post(tap: .cghidEventTap); usleep(40_000)
}

// MARK: keyboard, using the active layout (German z/y etc.)
struct Stroke { let code: CGKeyCode; let shift: Bool; let option: Bool }
func layoutMap(_ source: TISInputSource? = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()) -> [String: Stroke] {
  var m: [String: Stroke] = [:]
  guard let s = source, let raw = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return m }
  let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
  data.withUnsafeBytes { buf in
    let l = buf.bindMemory(to: UCKeyboardLayout.self).baseAddress!
    for (mod, sh, op) in [(0, false, false), (shiftKey, true, false), (optionKey, false, true), (shiftKey | optionKey, true, true)] {
      for c in 0..<UInt16(51) where c != 36 && c != 48 {
        var dead: UInt32 = 0, n = 0; var out = [UniChar](repeating: 0, count: 4)
        UCKeyTranslate(l, c, UInt16(kUCKeyActionDown), UInt32(mod >> 8) & 0xff, UInt32(LMGetKbdType()), 0, &dead, 4, &n, &out)
        guard dead == 0, n > 0 else { continue }
        let k = String(utf16CodeUnits: out, count: n)
        if m[k] == nil { m[k] = Stroke(code: c, shift: sh, option: op) }
      }
    }
  }
  return m
}
// Layouts without Latin letters (Russian, Greek, ...): macOS shortcuts then follow the last used Latin layout
func shortcutStroke(_ k: String, _ m: [String: Stroke]) -> Stroke? {
  m[k] ?? layoutMap(TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue())[k]
}
func press(_ code: CGKeyCode, _ flags: CGEventFlags, text: String? = nil) {
  for down in [true, false] {
    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
    e.flags = flags
    if let t = text { let u = Array(t.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
    e.post(tap: .cghidEventTap); usleep(12_000)
  }
}
let named: [String: Int] = ["return": 36, "enter": 36, "tab": 48, "space": 49, "backspace": 51, "delete": 51, "fwddelete": 117,
  "esc": 53, "escape": 53, "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
  "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]

func run(_ path: String, _ args: [String]) {
  let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
  p.standardOutput = FileHandle.nullDevice
  do { try p.run() } catch { die("\(path): \(error)") }
  p.waitUntilExit(); if p.terminationStatus != 0 { die("\(path) failed (\(p.terminationStatus))") }
}

let cmd = a.first ?? ""
if dialogFlag, !["click", "dclick", "rclick", "key"].contains(cmd) { die("--dialog only works with clicks and key") }
switch cmd {
case "shot", "zoom":
  guard a.count == 6 || (cmd == "shot" && a.count == 2) else { die(usage) }
  guard CGPreflightScreenCaptureAccess() else { die("no macOS Screen Recording permission for this session") }
  let region = a.count == 6
  let w = region ? Int(num(4)) : Int(display.width), h = region ? Int(num(5)) : Int(display.height)
  guard w > 0, h > 0 else { die("width and height must be positive") }
  if region, !display.contains(CGRect(x: Int(num(2)), y: Int(num(3)), width: w, height: h)) {
    die("the region must lie within the \(Int(display.width))x\(Int(display.height)) screen")
  }
  let folder = URL(fileURLWithPath: a[1]).deletingLastPathComponent().path
  guard FileManager.default.isWritableFile(atPath: folder) else { die("cannot write to \(folder)") }
  let file = URL(fileURLWithPath: a[1]).path   // absolute, so a leading dash is no option
  run("/usr/sbin/screencapture", ["-x", "-t", "png"] + (region ? ["-R\(Int(num(2))),\(Int(num(3))),\(w),\(h)"] : ["-m"]) + [file])
  if cmd == "shot" { run("/usr/bin/sips", ["-z", "\(h)", "\(w)", file]) }
  print("\(a[1]) \(w)x\(h) points" + (region ? ", offset \(Int(num(2))),\(Int(num(3)))" : ""))
case "windows":
  for w in onScreen() where (w[kCGWindowLayer as String] as? Int) == 0 {
    guard let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { continue }
    print("\(w[kCGWindowOwnerName as String] ?? "?")\t\(Int(r.minX)) \(Int(r.minY)) \(Int(r.width)) \(Int(r.height))\t\(w[kCGWindowName as String] ?? "")")
  }
case "click", "dclick", "rclick":
  let p = point(1), r = cmd == "rclick"; prepareInput(p); mouse(.mouseMoved, p)
  for n in 1...(cmd == "dclick" ? 2 : 1) {
    mouse(r ? .rightMouseDown : .leftMouseDown, p, r ? .right : .left, Int64(n))
    mouse(r ? .rightMouseUp : .leftMouseUp, p, r ? .right : .left, Int64(n))
  }
case "move": let p = point(1); prepareInput(); mouse(.mouseMoved, p)
case "drag":
  let p = point(1), q = point(3); prepareInput(); mouse(.mouseMoved, p); mouse(.leftMouseDown, p); usleep(100_000)
  for i in 1...20 { let t = Double(i) / 20; mouse(.leftMouseDragged, CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t)) }
  usleep(100_000); mouse(.leftMouseUp, q)
case "scroll":
  let p = point(1), dy = Int32(num(3)), dx = a.count > 4 ? Int32(num(4)) : 0
  guard abs(dy) <= 500, abs(dx) <= 500 else { die("scroll at most 500 lines at a time") }
  prepareInput(); mouse(.mouseMoved, p)
  for i in 0..<max(abs(dy), abs(dx)) {
    CGEvent(scrollWheelEvent2Source: src, units: .line, wheelCount: 2, wheel1: i < abs(dy) ? -dy.signum() : 0,
            wheel2: i < abs(dx) ? -dx.signum() : 0, wheel3: 0)!.post(tap: .cghidEventTap); usleep(15_000)
  }
case "type":
  guard a.count == 2 else { die("type takes one quoted argument") }
  let m = layoutMap()
  let text = a[1].replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
  if let bad = text.unicodeScalars.first(where: { $0.value < 32 && $0 != "\n" && $0 != "\t" || $0.value == 127 }) {
    die("text contains control character \(bad.value); use key instead")
  }
  prepareInput()
  for (i, c) in text.enumerated() {
    if i > 0, i % 10 == 0 { refuseSecurityDialogs() }
    if c == "\n" { press(36, []) } else if c == "\t" { press(48, []) }
    else if let s = m[String(c)] {
      var f: CGEventFlags = []; if s.shift { f.insert(.maskShift) }; if s.option { f.insert(.maskAlternate) }
      press(s.code, f, text: String(c))
    } else { press(0, [], text: String(c)) }
  }
  touchLock()
case "key":
  guard a.count == 2 || a.count == 3 else { die(usage) }
  var parts = a[1].lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
  if a[1].hasSuffix("++") || a[1] == "+" { parts = parts.filter { !$0.isEmpty } + ["+"] }
  var f: CGEventFlags = []; let k = parts.removeLast()
  if k.isEmpty { die("missing key in \(a[1])") }
  for p in parts { switch p {
    case "cmd", "command": f.insert(.maskCommand)
    case "shift": f.insert(.maskShift)
    case "alt", "opt", "option": f.insert(.maskAlternate)
    case "ctrl", "control": f.insert(.maskControl)
    default: die("unknown modifier \(p)") } }
  let code: CGKeyCode
  if let n = named[k] {
    code = CGKeyCode(n)
    if n >= 96 { f.insert(.maskSecondaryFn) }              // real arrow, navigation and F keys carry these flags
    if (123...126).contains(n) { f.insert(.maskNumericPad) }
  }
  else if let s = shortcutStroke(k, layoutMap()) { code = s.code; if s.shift { f.insert(.maskShift) }; if s.option { f.insert(.maskAlternate) } }
  else { die("unknown key \(k)") }
  if dialogFlag, named[k] == nil { die("--dialog only allows named keys such as return, esc, tab") }
  let count = a.count == 3 ? Int(num(2)) : 1
  guard (1...100).contains(count) else { die("count must be 1 to 100") }
  if dialogFlag, count != 1 { die("--dialog allows one key press") }
  prepareInput()
  for i in 0..<count { if i > 0, i % 10 == 0 { refuseSecurityDialogs() }; press(code, f) }
  touchLock()
case "preview", "describe", "arm":
  let first = cmd == "preview" ? 2 : 1
  guard a.count == first || a.count == first + 2 else { die(usage) }
  guard CGPreflightScreenCaptureAccess() else { die("no macOS Screen Recording permission for this session") }
  if cmd == "arm" { try? FileManager.default.removeItem(atPath: armPath) }
  guard let d = securityDialog() else { die("no macOS security dialog is open", 5) }
  let target = a.count > first ? point(first) : nil
  if cmd == "arm" {   // before the OCR, which can be slow
    let position = target.map { " \($0.x) \($0.y)" } ?? ""
    do { try "\(d.id)\(position)".write(toFile: armPath, atomically: true, encoding: .utf8) } catch { die("cannot write \(armPath)") }
  }
  func capture(_ args: [String]) -> CGImage {
    let tmp = NSTemporaryDirectory() + "mac-screen-\(getpid()).png"
    run("/usr/sbin/screencapture", ["-x", "-t", "png"] + args + [tmp])
    let picture = NSImage(contentsOfFile: tmp); try? FileManager.default.removeItem(atPath: tmp)
    guard let image = picture?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { die("could not capture the dialog") }
    return image
  }
  if cmd == "preview" {   // the dialog as it looks on screen, with some surroundings
    let area = d.frame.insetBy(dx: -30, dy: -30).intersection(display).integral
    let image = capture(["-R\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))"])
    let scale = CGFloat(image.width) / area.width
    let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    if let t = target {
      let q = CGPoint(x: (t.x - area.minX) * scale, y: CGFloat(image.height) - (t.y - area.minY) * scale)
      c.setStrokeColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); c.setLineWidth(3 * scale)
      c.strokeEllipse(in: CGRect(x: q.x - 16 * scale, y: q.y - 16 * scale, width: 32 * scale, height: 32 * scale))
      c.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
      c.fillEllipse(in: CGRect(x: q.x - 2 * scale, y: q.y - 2 * scale, width: 4 * scale, height: 4 * scale))
    }
    guard let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:]),
          (try? png.write(to: URL(fileURLWithPath: a[1]))) != nil else { die("cannot write \(a[1])") }
  }
  do {   // the dialog window alone, so nothing behind it is read; preview does this too, since the first OCR is slow
    let image = capture(["-o", "-l\(d.id)"]), area = d.frame
    let req = VNRecognizeTextRequest(); req.recognitionLanguages = ["de-DE", "en-US"]; req.usesLanguageCorrection = false
    try? VNImageRequestHandler(cgImage: image).perform([req])
    let lines: [(String, CGRect)] = (req.results ?? []).compactMap { o in
      guard let t = o.topCandidates(1).first?.string else { return nil }
      let b = o.boundingBox
      let f = CGRect(x: area.minX + b.minX * area.width, y: area.minY + (1 - b.maxY) * area.height, width: b.width * area.width, height: b.height * area.height)
      return (t, f)
    }
    if let t = target {
      let hit = lines.first { $0.1.insetBy(dx: -6, dy: -6).contains(t) }?.0
      print("Click on: " + (!d.frame.contains(t) ? "OUTSIDE the dialog" : hit.map { "\"\($0)\"" } ?? "no readable label at this position"))
    }
    print("Dialog (\(d.name)): " + lines.map(\.0).joined(separator: " | "))
  }
case "pos": let p = CGEvent(source: nil)!.location; print(Int(p.x), Int(p.y))
case "release": lock(release: true)
case "check-layouts":   // for test-tool.py: every installed layout must give working shortcuts; presses nothing
  let all = TISCreateInputSourceList([kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String] as CFDictionary, true)?
    .takeRetainedValue() as? [TISInputSource] ?? []
  var wrong = 0, native = 0
  for l in all {
    let m = layoutMap(l), keys = "abcdefghijklmnopqrstuvwxyz".map(String.init)
    if keys.allSatisfy({ m[$0] != nil }) { native += 1 }
    let missing = keys.filter { shortcutStroke($0, m) == nil }
    if !missing.isEmpty { wrong += 1; print("no shortcut keys", missing.joined(), "in", Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(l, kTISPropertyInputSourceID)).takeUnretainedValue()) }
  }
  print("\(all.count) layouts, \(native) with all Latin letters, \(wrong) wrong")
  exit(wrong > 0 || all.isEmpty ? 1 : 0)
default: die(usage)
}
