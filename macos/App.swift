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
  @Published var editing = false
  @Published var started = false
  @Published var help = false
  @Published var failedSave = false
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
  @Published var custom = false
  @Published var endpoint = ""
  @Published var model = ""
  @Published var savedEndpoint = ""
  @Published var savedModel = ""
  var matches: Bool {
    configured && custom == !savedEndpoint.isEmpty
      && (!custom || (endpoint == savedEndpoint && model == savedModel))
  }
  var destination: String { custom ? (URL(string: endpoint)?.host ?? "自定义接口") : "api.openai.com" }
  @Published var consent = false
  var next = Date.distantPast, version = 0
  var timer: Timer?
  init() {
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    title = "尚未启动"
    note = "配置期间不会发送屏幕截图"
    count = "0"
    Task {
      let info = await tool("status")
      configured = info["ok"] as? Bool == true
      savedEndpoint = info["endpoint"] as? String ?? ""
      savedModel = info["model"] as? String ?? ""
      endpoint = savedEndpoint
      model = savedModel
      custom = !endpoint.isEmpty
      cloud = configured ? "已配置" : "未配置"
      if configured { note = "密钥已保存，确认画面授权后即可开始" }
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
    guard matches, consent, !busy else { return }
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      note = "请允许屏幕录制并重新打开应用"
      return
    }
    started = true
    enabled = true
    next = Date.distantPast
    tick()
  }
  func save(_ key: String) {
    guard !busy, !enabled else { return }
    busy = true
    Task {
      defer { busy = false }
      let address = custom ? endpoint : ""
      let name = custom ? model : ""
      guard !custom || (!address.isEmpty && !name.isEmpty),
        let input = try? JSONSerialization.data(withJSONObject: [
          "endpoint": address, "model": name, "key": key,
        ])
      else {
        note = "请填写完整的 HTTPS 地址和模型名"
        return
      }
      consent = false
      shut = false
      configured = false
      failedSave = true
      guard await tool("set", input)["ok"] as? Bool == true else {
        note = "无法保存，请检查密钥格式"
        return
      }
      configured = await tool("verify")["ready"] as? Bool == true
      if configured {
        savedEndpoint = address
        savedModel = name
        editing = false
        started = false
        failedSave = false
      }
      cloud = configured ? "已验证" : "验证失败"
      note = configured ? "已验证，请确认画面授权" : "请检查网络与密钥"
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
      editing = false
      started = false
      failedSave = false
      consent = false
      shut = false
      key = ""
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
        if shut && !custom && r["custom"] as? Bool == false && second["custom"] as? Bool == false {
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
  func badge(_ i: Int, _ text: String, _ step: Int) -> some View {
    HStack(spacing: 7) {
      Text(step > i ? "✓" : String(i)).font(.system(size: 13, weight: .bold)).frame(
        width: 24, height: 24
      ).foregroundStyle(step >= i ? .white : sea).background(
        step >= i ? sea : mint.opacity(0.6), in: Circle())
      Text(text).font(.headline).foregroundStyle(step >= i ? sea : Color.secondary)
    }
  }
  var step: Int { m.editing || !m.configured ? 1 : (!m.consent || !m.started ? 2 : 3) }
  var setup: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("连接审核服务").font(.title2.bold())
      Text("推荐使用默认服务。只需提供自己的 API 密钥，用它来向服务商发送审核请求。").fixedSize(horizontal: false, vertical: true)
      Picker("服务", selection: $m.custom) {
        Text("OpenAI   ·   推荐").tag(false)
        Text("其他服务   ·   高级").tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      if m.custom {
        Text("需要支持图片输入的 Chat Completions 接口，请向服务商确认地址、模型和费用。").font(.callout).foregroundStyle(
          .secondary
        ).fixedSize(horizontal: false, vertical: true)
        TextField("完整地址，如 https://api.example.org/v1/chat/completions", text: $m.endpoint)
        TextField("视觉模型 ID", text: $m.model)
      } else {
        Link(
          "没有密钥？打开 OpenAI 密钥管理页 ↗",
          destination: URL(string: "https://platform.openai.com/api-keys")!)
      }
      SecureField("粘贴此服务的 API 密钥", text: $m.key)
      Label("验证只发送纯色测试图，密钥保存在本机钥匙串。", systemImage: "lock.shield").font(.callout).foregroundStyle(
        .secondary)
      HStack {
        Button(m.busy ? "验证中…" : "验证并继续") {
          m.save(m.key)
          m.key = ""
        }.buttonStyle(.borderedProminent).disabled(
          m.key.isEmpty || (m.custom && (m.endpoint.isEmpty || m.model.isEmpty)))
        if m.configured {
          Button("取消") {
            m.endpoint = m.savedEndpoint
            m.model = m.savedModel
            m.custom = !m.savedEndpoint.isEmpty
            m.editing = false
            m.key = ""
            m.note = "已保留当前服务"
          }
        }
        Spacer()
        if m.configured || m.failedSave { Button("删除密钥") { m.remove() } }
      }
    }.textFieldStyle(.roundedBorder).padding(20).background(
      .white, in: RoundedRectangle(cornerRadius: 18)
    ).disabled(m.busy)
      .onChange(of: m.custom) { _, _ in
        m.key = ""
        m.consent = false
        m.shut = false
      }
      .onChange(of: m.endpoint) { _, _ in
        m.key = ""
        m.consent = false
      }
  }
  var consentView: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("决定何时发送画面").font(.title2.bold())
      Label("仅亮屏解锁时，每 2 分钟向以下地址发送主屏缩略图", systemImage: "display")
      Text(m.destination).foregroundStyle(sea).font(.body.bold()).textSelection(.enabled)
      Text("聊天与通知也可能入图。截图不在本机保存，处理隐私前请暂停。识别可能出错，建议先使用默认提醒。").foregroundStyle(.secondary).fixedSize(
        horizontal: false, vertical: true)
      Toggle("我有权提交这些内容，并同意发送主屏截图", isOn: $m.consent)
      if !m.custom { Toggle("两次明确命中后请求关机，未保存的工作可能丢失", isOn: $m.shut) }
      Text("首次开始时，按系统提示允许屏幕录制。如系统要求重启应用，重新打开后再点开始。").font(.callout).fixedSize(
        horizontal: false, vertical: true)
      HStack {
        Button("开始守护") { m.toggle() }.buttonStyle(.borderedProminent).disabled(
          !m.consent || !m.matches || m.busy)
        Button("录屏权限") { permissions() }
        Spacer()
        Button("更换服务") { m.editing = true }
      }
    }.padding(20).background(.white, in: RoundedRectangle(cornerRadius: 18))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
        Text("专注守护").font(.system(size: 23, weight: .bold))
        Spacer()
        Button("使用帮助", systemImage: "questionmark.circle") { m.help = true }.buttonStyle(.plain)
      }.foregroundStyle(sea)
      if step < 3 {
        HStack {
          badge(1, "连接服务", step)
          Divider()
          badge(2, "授权画面", step)
          Divider()
          badge(3, "开始守护", step)
        }.frame(height: 26).frame(maxWidth: .infinity)
        if step == 1 { setup } else { consentView }
      } else {
        HStack {
          VStack(alignment: .leading, spacing: 9) {
            HStack {
              Circle().fill(m.enabled ? mint : Color.orange).frame(width: 8, height: 8)
              Text(m.title).font(.headline)
            }.foregroundStyle(mint)
            Text(m.left).font(.system(size: 40, weight: .semibold, design: .rounded))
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
            Image(systemName: "shield.lefthalf.filled").font(.system(size: 39)).foregroundStyle(
              mint)
          }.frame(width: 100, height: 100)
        }.foregroundStyle(.white).padding(14).background(
          LinearGradient(
            colors: [sea, Color(red: 0.02, green: 0.23, blue: 0.26)], startPoint: .topLeading,
            endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
        HStack(spacing: 16) {
          fact("上次成功", m.last, "clock")
          Divider()
          fact("本次成功", m.count, "chart.bar")
          Divider()
          fact(m.custom ? "视觉 API" : "OpenAI", m.matches ? m.cloud : "未验证", "network")
        }.frame(height: 56).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 17))
        HStack {
          Button(m.enabled ? "暂停守护" : "继续守护") { m.toggle() }.buttonStyle(.borderedProminent)
          Button("修改设置") {
            m.started = false
            m.consent = false
          }.disabled(m.enabled)
          Spacer()
          Text(m.shut ? "双重命中后关机" : "仅提醒").foregroundStyle(.secondary)
        }
        Text(m.enabled ? "关闭窗口后仍在运行。查看隐私内容前请先暂停。" : "已暂停。可修改设置，或点击继续守护。").font(.callout)
          .foregroundStyle(.secondary)
      }
      Label(m.note, systemImage: "info.circle").foregroundStyle(sea).lineLimit(2).frame(
        minHeight: 22)
    }.font(.system(size: 14)).controlSize(.large).tint(sea).padding(24).frame(width: 558)
      .background(Color(red: 0.94, green: 0.96, blue: 0.95)).preferredColorScheme(.light)
      .alert("专注守护使用帮助", isPresented: $m.help) {
        Button("知道了", role: .cancel) {}
      } message: {
        Text(
          "先验证密钥，再同意发送画面并点击开始。系统询问录屏权限时请选择专注守护。\n\n没有倒计时？检查录屏权限和网络。锁屏时自动待机。\n\n换服务时先暂停，再点击修改设置和更换服务。自定义模型仅提醒，可能产生费用。"
        )
      }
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
