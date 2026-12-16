import CoreGraphics
import Foundation
import ImageIO
import LocalAuthentication
import Security
import UniformTypeIdentifiers

// The key is only ever consumed by this signed helper and Apple's Keychain.
let service = "com.focusvision.standalone.v2"
let account = "owner"
let attrs: [String: Any] = [
  kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
  kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false,
]
let verified = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Application Support/FocusVisionStandalone/openai-verified")
func readKey() -> Data? {
  var query = attrs
  query[kSecReturnData as String] = true
  query[kSecMatchLimit as String] = kSecMatchLimitOne
  let context = LAContext()
  context.interactionNotAllowed = true
  query[kSecUseAuthenticationContext as String] = context
  var result: CFTypeRef?
  guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
  return result as? Data
}
func writeKey(_ raw: Data) -> Bool {
  guard
    let key = String(data: raw, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
    key.range(of: "^sk-[a-zA-Z0-9_+./=-]{16,1020}$", options: .regularExpression) != nil
  else { return false }
  let val = Data(key.utf8)
  try? FileManager.default.removeItem(at: verified)
  var q = attrs
  q[kSecValueData as String] = val
  q[kSecAttrLabel as String] = "FocusVision · OpenAI Moderation"
  q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
  let code = SecItemAdd(q as CFDictionary, nil)
  if code == errSecDuplicateItem {
    return SecItemUpdate(attrs as CFDictionary, [kSecValueData as String: val] as CFDictionary)
      == errSecSuccess
  }
  return code == errSecSuccess
}
final class LockedURL: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
func reply(_ obj: [String: Any], code: Int32 = 0) -> Never {
  if let raw = try? JSONSerialization.data(withJSONObject: obj) {
    FileHandle.standardOutput.write(raw)
  }
  exit(code)
}
func makeFrame(_ data: Data, verify: Bool, second: Bool = false) -> Data? {
  let cs = CGColorSpaceCreateDeviceRGB()
  var frame: CGImage?
  if verify {
    guard
      let c = CGContext(
        data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512, space: cs,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    c.setFillColor(red: 0.35, green: 0.72, blue: 0.78, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
    frame = c.makeImage()
  } else {
    guard data.count >= 60 && data.count <= 262144 && data.starts(with: [0xff, 0xd8]),
      let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) == 1,
      CGImageSourceGetType(src) as String? == UTType.jpeg.identifier,
      let attrs = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
      let w = attrs[kCGImagePropertyPixelWidth as String] as? Int,
      let h = attrs[kCGImagePropertyPixelHeight as String] as? Int,
      (1...512).contains(w), (1...512).contains(h),
      let decoded = CGImageSourceCreateImageAtIndex(src, 0, nil),
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    c.draw(decoded, in: CGRect(x: 0, y: 0, width: w, height: h))
    frame = c.makeImage()
  }
  guard let img = frame else { return nil }
  let out = NSMutableData()
  guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)
  else { return nil }
  CGImageDestinationAddImage(
    dest, img, [kCGImageDestinationLossyCompressionQuality: (second ? 0.68 : 0.86)] as CFDictionary)
  guard CGImageDestinationFinalize(dest) else { return nil }
  return out as Data
}

struct Review: Decodable {
  struct Result: Decodable {
    struct Classes: Decodable { let sexual: Bool }
    struct Scores: Decodable { let sexual: Double }
    struct Inputs: Decodable { let sexual: [String] }
    let flagged: Bool
    let categories: Classes
    let category_scores: Scores
    let category_applied_input_types: Inputs
  }
  let results: [Result]
  let model: String
}
func classify(_ raw: Data) -> (Bool, Double)? {
  guard let response = try? JSONDecoder().decode(Review.self, from: raw),
    response.model.hasPrefix("omni-moderation-"), response.results.count == 1,
    let r = response.results.first, r.category_applied_input_types.sexual.contains("image"),
    !r.categories.sexual || r.flagged, (0...1).contains(r.category_scores.sexual)
  else { return nil }
  return (r.categories.sexual, r.category_scores.sexual)
}
func requestBody(_ image: Data) throws -> Data {
  let body: [String: Any] = [
    "model": "omni-moderation-latest",
    "input": [
      [
        "type": "image_url",
        "image_url": ["url": "data:image/jpeg;base64," + image.base64EncodedString()],
      ]
    ],
  ]
  return try JSONSerialization.data(withJSONObject: body)
}
func moderate(_ data: Data, verify: Bool, second: Bool) {
  guard let image = makeFrame(data, verify: verify, second: second), image.count >= 60,
    image.count <= 262144, let payload = try? requestBody(image)
  else { reply(["error": "invalid_image"], code: 4) }
  guard let raw = readKey(), let key = String(data: raw, encoding: .utf8) else {
    reply(["error": "missing_key"], code: 3)
  }
  var req = URLRequest(
    url: URL(string: "https://api.openai.com/v1/moderations")!,
    cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 12)
  req.httpMethod = "POST"
  req.setValue("application/json", forHTTPHeaderField: "Content-Type")
  req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
  req.httpBody = payload
  let cfg = URLSessionConfiguration.ephemeral
  cfg.urlCache = nil
  cfg.httpCookieStorage = nil
  cfg.urlCredentialStorage = nil
  cfg.httpShouldSetCookies = false
  cfg.timeoutIntervalForResource = 15
  let session = URLSession(configuration: cfg, delegate: LockedURL(), delegateQueue: nil)
  session.dataTask(with: req) { data, resp, err in
    guard err == nil, let r = resp as? HTTPURLResponse else { reply(["error": "network"], code: 5) }
    guard r.statusCode == 200 else {
      if r.statusCode == 401 { try? FileManager.default.removeItem(at: verified) }
      let status = [401, 403, 413, 429].contains(r.statusCode) ? r.statusCode : 502
      reply(["error": "api", "status": status], code: 6)
    }
    guard let data = data, data.count < 524288, let result = classify(data) else {
      reply(["error": "response"], code: 7)
    }
    if verify {
      guard !result.0, (try? Data("openai-v1".utf8).write(to: verified, options: .atomic)) != nil
      else { reply(["error": "setup"], code: 8) }
      reply(["ready": true])
    }
    reply(["sexual": result.0, "score": result.1])
  }.resume()
  dispatchMain()
}
guard CommandLine.arguments.count == 2 else { exit(2) }
switch CommandLine.arguments[1] {
case "delete":
  SecItemDelete(attrs as CFDictionary)
  try? FileManager.default.removeItem(at: verified)
  exit(0)
case "set": exit(writeKey(FileHandle.standardInput.readDataToEndOfFile()) ? 0 : 1)
case "exists": exit(readKey() != nil ? 0 : 3)
case "status":
  exit(FileManager.default.fileExists(atPath: verified.path) && readKey() != nil ? 0 : 3)
case "review", "verify", "confirm":
  moderate(
    FileHandle.standardInput.readDataToEndOfFile(), verify: CommandLine.arguments[1] == "verify",
    second: CommandLine.arguments[1] == "confirm")
case "selftest":
  guard let sample = makeFrame(Data(), verify: true), makeFrame(sample, verify: false) != nil,
    makeFrame(sample, verify: false, second: true) != nil, makeFrame(Data(), verify: false) == nil
  else { exit(2) }
  let safe =
    #"{"model":"omni-moderation-latest","results":[{"flagged":true,"categories":{"sexual":false,"violence":true},"category_scores":{"sexual":0.01},"category_applied_input_types":{"sexual":["image"]}}]}"#
  let positive = safe.replacingOccurrences(of: "false", with: "true").replacingOccurrences(
    of: "0.01", with: "0.99")
  guard classify(Data(safe.utf8))?.0 == false, classify(Data(positive.utf8))?.0 == true,
    classify(Data(positive.replacingOccurrences(of: "image", with: "text").utf8)) == nil,
    classify(Data(positive.replacingOccurrences(of: "0.99", with: "5.0").utf8)) == nil,
    classify(Data(positive.replacingOccurrences(of: "true", with: "1").utf8)) == nil,
    classify(Data()) == nil,
    let body = try? requestBody(sample),
    String(decoding: body, as: UTF8.self).contains("omni-moderation-latest")
  else { exit(4) }
  reply(["reencode": true, "sampleLabels": true, "imageOnly": true])
default: exit(2)
}
