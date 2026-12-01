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
    static let serverBase = "https://www.liangshukeji.uno"
    static let appKey     = "AK_aad750288269b3c7"
    static let appSecret  = "SK_df2db57faddcbf3af3d01ef53f81216a8033b262da2e6933"
    static let heartbeatInterval: TimeInterval = 5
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

    @Published private(set) var status: LicenseStatus = .unactivated
    @Published private(set) var expiresAt: TimeInterval = 0
    @Published private(set) var lastMessage: String = ""
    @Published private(set) var busy: Bool = false

    /// 通过校验后为 true，App 才允许展示主界面
    var isVerified: Bool { status == .active }

    private var token: String?
    private var timer: Timer?
    private var failCount = 0
    private let deviceId: String

    // MARK: 初始化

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

    private func post(_ path: String,
                      body: [String: Any],
                      completion: @escaping (Bool, [String: Any]?, String?) -> Void) {
        guard let url = URL(string: LicenseConfig.serverBase + path) else {
            completion(false, nil, "地址无效")
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 12
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, resp, err in
            if let err = err {
                DispatchQueue.main.async { completion(false, nil, err.localizedDescription) }
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion(false, nil, "服务器返回异常") }
                return
            }
            DispatchQueue.main.async { completion(true, json, nil) }
        }.resume()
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
            self.parseExpires(data["expires_at"])
            self.save()
            self.failCount = 0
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

    private func beat() {
        guard let tk = token else { return }

        post("/api/heartbeat", body: ["token": tk, "deviceId": deviceId]) { [weak self] ok, json, err in
            guard let self = self else { return }

            if err != nil {
                self.failCount += 1
                return   // 网络问题不影响本地状态
            }
            guard let json = json else { return }

            if let success = json["ok"] as? Bool, success {
                self.failCount = 0
                if let data = json["data"] as? [String: Any] {
                    if let rm = data["remain_ms"] as? Double, rm > 0 {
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
                self.token = nil
                self.expiresAt = 0
                self.save()
                self.stopHeartbeat()
                self.status = (code == "EXPIRED") ? .expired : .suspended
                self.lastMessage = (e?["message"] as? String) ?? "授权已失效"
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
