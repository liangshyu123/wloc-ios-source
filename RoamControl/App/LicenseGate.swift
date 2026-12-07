//
//  LicenseGate.swift
//  卡密验证 —— 复用 km-verify 服务端
//

import Foundation
import SwiftUI
import UIKit
import CryptoKit

// MARK: - 配置

enum LicenseConfig {
    /// 新服务器（多地址竞速用）
    static let serverBase = "https://www.liangshukeji.cn"
    static let serverHosts = [
        "https://www.liangshukeji.cn",
        "https://liangshukeji.cn",
        "https://47.243.208.80",
    ]
#if KAMI_AGENT
    /// 副应用：独立卡密池
    static let appKey     = "AK_cc9c4fc5cdf555fe"
    static let appSecret  = "SK_866af6d786b5390bd24d0ce3ce2ed5ade500b507081c4e4d"
#else
    /// 主应用：与 Reloc 主应用共用卡密池
    static let appKey     = "AK_6aca768b9c09d78b"
    static let appSecret  = "SK_17e207dbed95a67abf4debccfb4aca596706da0c24fd9b96"
#endif
    static let heartbeatInterval: TimeInterval = 1
}

// MARK: - 状态

enum LicenseStatus: Int {
    case unactivated = 0
    case activating  = 1
    case active      = 2
    case suspended   = 3
    case expired     = 4
}

// MARK: - 校验器

@MainActor
final class LicenseGate: ObservableObject {

    // ---- 后台弹窗配置（全部 @Published，界面实时跟随）----
    @Published private(set) var uiTitle: String = "欢迎使用"
    @Published private(set) var uiSubtitle: String = "卡密验证 · 一机一码"
    @Published private(set) var uiNotice: String = ""
    @Published private(set) var uiContact: String = ""
    @Published private(set) var uiCoverUrl: String = ""
    @Published private(set) var uiTemplate: String = "blue"
    @Published private(set) var uiCustomButtons: [[String: String]] = []
    @Published private(set) var uiTrialEnabled: Bool = true
    @Published private(set) var uiPasteEnabled: Bool = true
    @Published private(set) var uiTrialBtnText: String = "免费试用 1 小时"

    /// 后台是否主动终止（封禁/删卡/踢下线）
    @Published private(set) var serverRevoked: Bool = UserDefaults.standard.bool(forKey: "wloc.serverRevoked") {
        didSet { UserDefaults.standard.set(serverRevoked, forKey: "wloc.serverRevoked") }
    }
    /// 终止原因，用于第一层弹窗
    @Published private(set) var revokeReason: RevokeReason?
    @Published private(set) var revokeMessage: String?

    @Published private(set) var status: LicenseStatus = .unactivated
    @Published private(set) var expiresAt: TimeInterval = 0
    @Published private(set) var lastMessage: String = ""
    @Published private(set) var busy: Bool = false

    /// 通过校验后为 true，App 才允许展示主界面
    var isVerified: Bool { status == .active }

    private var token: String?
    private var timer: Timer?
    private var recheckTimer: Timer?
    private var failCount = 0
    private let deviceId: String

    // MARK: 初始化

    static let shared = LicenseGate()

    init() {
        self.deviceId = LicenseGate.makeDeviceId()
        restore()
        loadUIConfig()
    }

    /// 从后台拉弹窗配置
    func loadUIConfig() {
        let uiPath = "/card/x/ui/" + LicenseConfig.appKey
        guard let url = URL(string: LicenseConfig.serverBase + uiPath) else { return }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 10
        URLSession.shared.dataTask(with: req) { [weak self] data, _, err in
            guard let data = data, err == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = json["data"] as? [String: Any] else { return }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let v = d["title"] as? String, !v.isEmpty { self.uiTitle = v }
                if let v = d["subtitle"] as? String, !v.isEmpty { self.uiSubtitle = v }
                if let v = d["notice"] as? String { self.uiNotice = v }
                if let v = d["contact"] as? String { self.uiContact = v }
                if let v = d["coverUrl"] as? String { self.uiCoverUrl = v }
                if let v = d["template"] as? String, !v.isEmpty { self.uiTemplate = v }
                if let v = d["trialEnabled"] as? Bool { self.uiTrialEnabled = v }
                if let v = d["pasteEnabled"] as? Bool { self.uiPasteEnabled = v }
                if let v = d["trialBtn"] as? String, !v.isEmpty { self.uiTrialBtnText = v }
                if let arr = d["buttons"] as? [[String: Any]] {
                    self.uiCustomButtons = arr.compactMap { item in
                        guard let t = item["text"] as? String, !t.isEmpty else { return nil }
                        return ["text": t, "url": (item["url"] as? String) ?? ""]
                    }
                }
                NSLog("[KAMI] UI config loaded: %@ / %d buttons", self.uiTitle, self.uiCustomButtons.count)
            }
        }.resume()
    }

    // MARK: 设备标识（Keychain 持久，卸载重装不变）

    private static let kcService = "com.roam.license"
    private static let kcAccount = "device_id"

    private static func makeDeviceId() -> String {
        if let saved = KeychainStore.get(service: kcService, account: kcAccount),
           !saved.isEmpty {
            return saved
        }
        var seed = ""
        if let idfv = UIDevice.current.identifierForVendor?.uuidString {
            seed = idfv
        }
        if seed.isEmpty { seed = UUID().uuidString }

        let digest = SHA256.hash(data: Data(seed.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        KeychainStore.set(service: kcService, account: kcAccount, value: hex)
        return hex
    }

    /// 从服务器刷新剩余时间（切回前台时调用）
    func refreshExpiry() {
        guard let tk = token else { return }
        post("/api/heartbeat", body: ["token": tk, "deviceId": deviceId]) { [weak self] ok, json, _ in
            guard let self = self, let json = json else { return }
            guard let success = json["ok"] as? Bool, success,
                  let data = json["data"] as? [String: Any] else { return }
            if let rm = data["remain_ms"] as? Double, rm > 0 {
                self.expiresAt = Date().timeIntervalSince1970 + rm / 1000.0
                self.save()
            }
        }
    }

    // MARK: 网络

    /// POST：多地址竞速，非 2xx 也把 body 带回来（用于读 error.code）
    private func post(_ path: String,
                      body: [String: Any],
                      completion: @escaping (Bool, [String: Any]?, String?) -> Void) {
        let hosts = LicenseConfig.serverHosts
        let group = DispatchGroup()
        let lock = NSLock()
        var done = false
        var errors: [String] = []

        for base in hosts {
            guard let url = URL(string: base + path) else { continue }
            group.enter()
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 12
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            // IP 直连补 Host 头
            if let h = URL(string: base)?.host, h.rangeOfCharacter(from: .letters) == nil {
                req.setValue("www.liangshukeji.cn", forHTTPHeaderField: "Host")
            }

            URLSession.shared.dataTask(with: req) { data, resp, err in
                defer { group.leave() }
                if let err = err {
                    lock.lock(); errors.append(base + ": " + err.localizedDescription); lock.unlock()
                    return
                }
                let http = resp as? HTTPURLResponse
                let code = http?.statusCode ?? -1
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    lock.lock(); errors.append(base + ": 状态(code) 无响应体"); lock.unlock()
                    return
                }
                let apiOk = (json["ok"] as? Bool) == true || (json["ok"] as? NSNumber)?.intValue == 1
                lock.lock()
                let already = done
                if !already { done = true }
                lock.unlock()
                if already { return }
                // 成功或业务失败都回调（业务失败带 json，供上层读 error.code）
                DispatchQueue.main.async {
                    completion(apiOk && (200...299).contains(code), json, apiOk ? nil : (json["error"] as? [String: Any])?["message"] as? String)
                }
            }.resume()
        }

        group.notify(queue: .main) {
            lock.lock()
            let finished = done
            let detail = errors.joined(separator: "; ")
            lock.unlock()
            if !finished {
                completion(false, nil, "网络连接失败 [" + detail + "]")
            }
        }
    }

    // MARK: 激活

    func activate(cardKey: String) {
        let key = cardKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            lastMessage = "卡密不能为空"
            return
        }
        busy = true
        lastMessage = "验证中…"

        post("/api/activate", body: [
            "appKey": LicenseConfig.appKey,
            "appSecret": LicenseConfig.appSecret,
            "key": key,
            "deviceId": deviceId,
            "deviceName": UIDevice.current.name
        ]) { [weak self] ok, json, err in
            guard let self = self else { return }
            self.busy = false

            if let err = err {
                self.lastMessage = err
                return
            }
            guard let json = json else {
                self.lastMessage = "服务器无响应"
                return
            }
            guard let success = json["ok"] as? Bool, success else {
                let e = json["error"] as? [String: Any]
                self.lastMessage = (e?["message"] as? String) ?? "激活失败"
                return
            }
            guard let data = json["data"] as? [String: Any],
                  let tk = data["token"] as? String else {
                self.lastMessage = "令牌缺失"
                return
            }

            self.token = tk
            if let plan = data["plan"] as? [String: Any], (plan["type"] as? String) == "permanent" {
                // 永久卡：expires_at 是 null，不能让它算成已到期
                self.expiresAt = Date().timeIntervalSince1970 + 100 * 365 * 86400
            } else {
                self.parseExpires(data["expires_at"])
            }
            self.save()
            self.failCount = 0
            self.recheckTimer?.invalidate()
            self.recheckTimer = nil
            self.serverRevoked = false
            self.revokeReason = nil
            self.revokeMessage = nil
            self.status = .active
            self.lastMessage = "激活成功"
            self.startHeartbeat()
        }
    }

    // MARK: 试用

    func startTrial() {
        if LicenseGate.trialUsed() {
            lastMessage = "本机已试用过"
            return
        }
        busy = true
        lastMessage = "申请试用中…"

        post("/card/x/trial", body: [
            "udid": deviceId,
            "hours": 1
        ]) { [weak self] ok, json, err in
            guard let self = self else { return }
            self.busy = false

            if let err = err {
                self.lastMessage = err
                return
            }
            guard let json = json,
                  let okFlag = json["ok"] as? Int, okFlag == 1,
                  let code = json["code"] as? String else {
                let msg = (json?["msg"] as? String) ?? "试用申请失败"
                self.lastMessage = msg
                return
            }

            LicenseGate.markTrialUsed()
            self.activate(cardKey: code)
        }
    }

    // MARK: 心跳

    func startHeartbeat() {
        stopHeartbeat()
        guard token != nil else { return }

        let t = Timer(timeInterval: LicenseConfig.heartbeatInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.beat() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        Task { @MainActor in self.beat() }
    }

    func stopHeartbeat() {
        timer?.invalidate()
        timer = nil
    }

    /// 被服务端终止后不再彻底停跳：每 30 秒复查一次，
    /// 后台解封 / 续费 / 加时后客户端能自动恢复，不需要杀进程重开。
    private func scheduleRevokedRecheck() {
        stopHeartbeat()
        recheckTimer?.invalidate()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.beat() }
        }
        RunLoop.main.add(t, forMode: .common)
        recheckTimer = t
    }

    private func beat() {
        guard let tk = token else { return }

        post("/api/heartbeat", body: ["token": tk, "deviceId": deviceId]) { [weak self] ok, json, err in
            guard let self = self else { return }

            // 关键：只有「完全没有响应体」才算网络失败；
            // 业务失败（封禁/删卡/解绑/到期）同样会带 err 文案，不能在这里 return，
            // 否则硬错误码永远读不到，后台操作对客户端等于无效。
            if json == nil {
                self.failCount += 1
                return
            }
            guard let json = json else { return }

            if let success = json["ok"] as? Bool, success {
                self.failCount = 0
                if self.serverRevoked {
                    self.recheckTimer?.invalidate(); self.recheckTimer = nil
                    self.serverRevoked = false
                    self.revokeReason = nil
                    self.revokeMessage = nil
                    if self.timer == nil { self.startHeartbeat() }
                }
                if let data = json["data"] as? [String: Any] {
                    if let plan = data["plan"] as? [String: Any], (plan["type"] as? String) == "permanent" {
                        // 永久卡：保持永久，不参与倒计时
                        self.expiresAt = Date().timeIntervalSince1970 + 100 * 365 * 86400
                        self.save()
                    } else if let rm = data["remain_ms"] as? Double {
                        // 后台加时 / 减时 / 改成已到期：一律以服务端为准
                        self.expiresAt = Date().timeIntervalSince1970 + rm / 1000.0
                        self.save()
                    }
                }
                self.status = .active
                return
            }

            // 失败：判断错误码
            let e = json["error"] as? [String: Any]
            let code = (e?["code"] as? String) ?? ""

            let hardCodes: Set<String> = [
                "KEY_BANNED", "KEY_DISABLED", "KEY_NOT_FOUND", "KEY_REVOKED",
                "DEVICE_MISMATCH", "DEVICE_LIMIT", "SESSION_INVALID", "EXPIRED"
            ]

            if hardCodes.contains(code) {
                // 保留 token 与本地记录，只标记终止状态 + 弹两层窗
                self.scheduleRevokedRecheck()
                self.revokeReason = RevokeReason.from(code: code)
                self.revokeMessage = (e?["message"] as? String)
                self.lastMessage = (e?["message"] as? String) ?? "授权已失效"
                if code == "EXPIRED" {
                    self.status = .expired
                } else {
                    self.serverRevoked = true
                    self.status = .suspended
                }
            }
        }
    }

    // MARK: 到期解析

    private func parseExpires(_ value: Any?) {
        guard let s = value as? String else { return }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) {
            expiresAt = d.timeIntervalSince1970
            return
        }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) {
            expiresAt = d.timeIntervalSince1970
        }
    }

    // MARK: 本地持久化

    private static let kcToken   = "token"
    private static let kcExpires = "expires"
    private static let kcTrial   = "trial_used"

    private func save() {
        if let t = token {
            KeychainStore.set(service: LicenseGate.kcService, account: LicenseGate.kcToken, value: t)
        } else {
            KeychainStore.delete(service: LicenseGate.kcService, account: LicenseGate.kcToken)
        }
        KeychainStore.set(service: LicenseGate.kcService,
                          account: LicenseGate.kcExpires,
                          value: String(expiresAt))
    }

    private func restore() {
        guard let t = KeychainStore.get(service: LicenseGate.kcService, account: LicenseGate.kcToken),
              !t.isEmpty else { return }
        token = t
        if let e = KeychainStore.get(service: LicenseGate.kcService, account: LicenseGate.kcExpires),
           let v = Double(e) {
            expiresAt = v
        }
        // 上次被后台终止过：保持锁定，交给心跳复查来恢复
        if serverRevoked {
            status = .suspended
            startHeartbeat()
            return
        }
        // 本地记录未过期就先进去
        if expiresAt <= 0 || expiresAt > Date().timeIntervalSince1970 {
            status = .active
            startHeartbeat()
        }
    }

    static func trialUsed() -> Bool {
        KeychainStore.get(service: kcService, account: kcTrial) == "1"
    }

    static func markTrialUsed() {
        KeychainStore.set(service: kcService, account: kcTrial, value: "1")
    }
}

// MARK: - Keychain

enum KeychainStore {
    static func set(service: String, account: String, value: String) {
        guard let data = value.data(using: .utf8) else { return }
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(service: String, account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(service: String, account: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
    }
}
