import Carbon.HIToolbox
import ScreenCaptureKit
import SwiftUI

let sea = Color(red: 0.025, green: 0.34, blue: 0.32)
let mint = Color(red: 0.72, green: 0.99, blue: 0.84)
let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Application Support/FocusVisionStandalone")
func stamp(_ d: Date) -> String {
  let f = DateFormatter()
  f.dateFormat = "HH:mm:ss"
  return f.string(from: d)
}
func tool(_ op: String, _ input: Data = Data()) async -> [String: Any] {
  await Task.detached {
    let p = Process()
    let i = Pipe()
    let o = Pipe()
    p.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent(
      "Review")
    p.arguments = [op]
    p.standardInput = i
    p.standardOutput = o
    p.standardError = FileHandle.nullDevice
    do {
      try p.run()
      try i.fileHandleForWriting.write(contentsOf: input)
      try i.fileHandleForWriting.close()
      let data = o.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      guard p.terminationStatus == 0 else { return [:] }
      if data.isEmpty { return ["ok": true] }
      return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    } catch { return [:] }
  }.value
}
@MainActor final class Model: ObservableObject {
  @Published var title = "准备中"
  @Published var last = "—"
  @Published var note = "正在连接…"
  @Published var count = "—"
  @Published var left = "--:--"
  @Published var cloud = "检查中"
  @Published var enabled = false
  @Published var configured = false
  @Published var busy = false
  @Published var shut = false
  @Published var key = ""
  @Published var consent = false
  var next = Date.distantPast, version = 0
  var timer: Timer?
  init() {
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    title = "尚未启动"
    note = "请先配置自己的 OpenAI 密钥"
    count = "0"
    Task {
      configured = await tool("status")["ok"] as? Bool == true
      cloud = configured ? "已配置" : "未配置"
      if configured { note = "点击开始后，允许系统录屏" }
    }
    tick()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick() }
    }
  }
  func tick() {
    if enabled && !busy {
      if !usable {
        title = "待机中"
        note = "锁屏、息屏或安全输入时自动暂停"
        left = "--:--"
        return
      }
      if next <= Date() {
        busy = true
        title = "送审中"
        note = "正在审核主屏幕"
        let n = version
        Task { await sample(n) }
      } else if title == "待机中" {
        title = "全屏审核"
        note = "已自动恢复"
      }
    }
    let s = max(0, Int(ceil(next.timeIntervalSinceNow)))
    left = enabled && s > 0 ? String(format: "%02d:%02d", s / 60, s % 60) : "--:--"
  }
  var usable: Bool {
    guard !IsSecureEventInputEnabled(), CGDisplayIsAsleep(CGMainDisplayID()) == 0,
      let d = CGSessionCopyCurrentDictionary() as? [String: Any],
      d["kCGSSessionOnConsoleKey"] as? Bool == true, d["CGSSessionScreenIsLocked"] as? Bool != true,
      let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    else { return false }
    return ![
      "com.apple.loginwindow", "com.apple.Passwords", "com.apple.keychainaccess",
      "com.apple.ScreenSaver.Engine",
    ].contains(id)
  }
  func toggle() {
    version += 1
    if enabled {
      enabled = false
      title = "已暂停"
      note = "不再发送新画面"
      left = "--:--"
      return
    }
    guard configured, !busy else { return }
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      note = "请允许屏幕录制并重新打开应用"
      return
    }
    enabled = true
    next = Date.distantPast
    tick()
  }
  func save(_ key: String) {
    guard !busy, !enabled else { return }
    busy = true
    Task {
      defer { busy = false }
      guard await tool("set", Data(key.utf8))["ok"] as? Bool == true else {
        note = "无法保存，请检查密钥格式"
        return
      }
      configured = await tool("verify")["ready"] as? Bool == true
      cloud = configured ? "已验证" : "验证失败"
      note = configured ? "已就绪，点击开始审核" : "请检查网络与密钥"
    }
  }
  func remove() {
    guard !busy, !enabled else { return }
    busy = true
    Task {
      defer { busy = false }
      _ = await tool("delete")
      configured = false
      cloud = "未配置"
      note = "已删除本机密钥"
    }
  }
  func sample(_ n: Int) async {
    defer { busy = false }
    do {
      let all = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      guard enabled, n == version, usable,
        let d = all.displays.first(where: { $0.displayID == CGMainDisplayID() })
      else { return }
      let cfg = SCStreamConfiguration()
      let k = min(1, 512.0 / Double(max(d.width, d.height)))
      cfg.width = max(1, Int(Double(d.width) * k))
      cfg.height = max(1, Int(Double(d.height) * k))
      cfg.showsCursor = false
      let img = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: d, excludingWindows: []), configuration: cfg)
      guard enabled, n == version, usable,
        let data = NSBitmapImageRep(cgImage: img).representation(
          using: .jpeg, properties: [.compressionFactor: 0.82])
      else { return }
      next = Date().addingTimeInterval(120)
      func high(_ r: [String: Any]) -> Bool {
        r["sexual"] as? Bool == true && (r["score"] as? Double ?? 0) >= 0.90
      }
      let r = await tool("review", data)
      guard enabled, n == version else { return }
      guard let adult = r["sexual"] as? Bool else { throw URLError(.badServerResponse) }
      last = stamp(Date())
      count = String((Int(count) ?? 0) + 1)
      cloud = "已连接"
      title = "全屏审核"
      note = adult ? "发现可能的成人内容" : "最近一次审核完成"
      if high(r) {
        let second = await tool("confirm", data)
        guard enabled, n == version, high(second) else { return }
        title = "检测到风险"
        note = "同一画面两次命中，可能存在误判"
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        if shut {
          var err: NSDictionary?
          _ = NSAppleScript(source: "tell application \"System Events\" to shut down")?
            .executeAndReturnError(&err)
          if err != nil { note = "关机请求未完成，请检查系统授权" }
        } else {
          NSSound.beep()
        }
      }
    } catch {
      if enabled, n == version {
        title = "审核失败"
        note = "请检查录屏授权、网络和密钥，30 秒后重试"
        next = Date().addingTimeInterval(30)
      }
    }
  }
}
struct Face: View {
  @ObservedObject var m: Model
  func fact(_ name: String, _ value: String, _ icon: String) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Label(name, systemImage: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(
        .secondary)
      Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
        Text("专注守护").font(.system(size: 24, weight: .bold))
        Spacer()
        Text("独立版")
      }.foregroundStyle(sea)
      HStack {
        VStack(alignment: .leading, spacing: 9) {
          HStack {
            Circle().fill(m.enabled ? mint : Color.orange).frame(width: 8, height: 8)
            Text(m.title).font(.headline)
          }.foregroundStyle(mint)
          Text(m.left).font(.system(size: 53, weight: .semibold, design: .rounded))
            .monospacedDigit()
          Text("距离下次审核  ·  约每 2 分钟一次").font(.system(size: 13))
        }
        Spacer()
        ZStack {
          Circle().stroke(.white.opacity(0.16), lineWidth: 7)
          Circle().trim(
            from: 0, to: m.enabled ? max(0, min(1, m.next.timeIntervalSinceNow / 120)) : 0
          ).stroke(mint, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(
            .degrees(-90))
          Image(systemName: "shield.lefthalf.filled").font(.system(size: 39)).foregroundStyle(mint)
        }.frame(width: 100, height: 100)
      }.foregroundStyle(.white).padding(24).background(
        LinearGradient(
          colors: [sea, Color(red: 0.02, green: 0.23, blue: 0.26)], startPoint: .topLeading,
          endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
      HStack(spacing: 16) {
        fact("上次成功", m.last, "clock")
        Divider()
        fact("本次成功", m.count, "chart.bar")
        Divider()
        fact("OpenAI", m.cloud, "network")
      }.frame(height: 56).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 17))
      Label(m.note.isEmpty ? "正在获取状态" : m.note, systemImage: "info.circle").font(.system(size: 14))
        .foregroundStyle(sea).lineLimit(2).frame(height: 32)
      HStack {
        SecureField("自己的 OpenAI API 密钥", text: $m.key).textFieldStyle(.roundedBorder)
        Button("保存并验证") {
          m.save(m.key)
          m.key = ""
        }.disabled(m.key.isEmpty)
        Button("删除密钥") { m.remove() }
      }.disabled(m.enabled || m.busy)
      Text("密钥保存在本机钥匙串，验证时发送纯色测试图。仅在亮屏解锁时发送主屏截图，可能包含消息与通知。截图不在本机保存。").foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Toggle("我同意将主屏截图发送到 OpenAI，并有权提交可见内容", isOn: $m.consent).disabled(m.enabled)
      Toggle("同一帧两次成人内容评分均 ≥ 0.90 时请求关机，可能丢失工作", isOn: $m.shut).disabled(m.enabled)
      HStack {
        Button(m.enabled ? "暂停审核" : "开始审核") { m.toggle() }.buttonStyle(.borderedProminent).disabled(
          !m.enabled && (!m.consent || !m.configured || m.busy))
        Button("屏幕录制权限") { permissions() }
        Spacer()
        Text("默认仅提醒").foregroundStyle(.secondary)
      }
    }.font(.system(size: 14)).controlSize(.large).tint(sea).padding(26).frame(width: 548)
      .background(Color(red: 0.94, green: 0.96, blue: 0.95)).preferredColorScheme(.light)
  }
  func permissions() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }
}
@main struct AppMain: App {
  @StateObject private var m = Model()
  var body: some Scene {
    Window("专注守护", id: "main") { Face(m: m) }.windowResizability(.contentSize).windowStyle(
      .hiddenTitleBar)
    MenuBarExtra(m.enabled ? "全屏审核" : "守护待机", systemImage: "shield") { MenuItems(m: m) }
  }
}
struct MenuItems: View {
  @Environment(\.openWindow) var open
  @ObservedObject var m: Model
  var body: some View {
    Text(m.title)
    Button("打开面板") {
      open(id: "main")
      NSApp.activate(ignoringOtherApps: true)
    }
    if m.enabled { Button("暂停审核") { m.toggle() } }
    Button("退出") { NSApp.terminate(nil) }
  }
}
