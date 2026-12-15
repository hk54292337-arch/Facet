// SPDX-License-Identifier: GPL-3.0-only
//
//  TrialGate.swift
//  免费体验计时、云端时长配置与到期即时锁定。
//

import Foundation
import CryptoKit
import UIKit

enum TrialCloud {
    struct Config {
        var enabled: Bool
        var duration: TimeInterval
        var blockApply: Bool

        static let fallback = Config(enabled: true, duration: 600, blockApply: false)
    }

    static let configURL = URL(string: "https://gggggka.bond/api/v1/public/config")!
    static let marker = "iphone-theme-config:"

    private static let cacheKey = "trial.cloud.config.v1"
    private static let fetchedAtKey = "trial.cloud.fetchedAt.v1"
    private static let minDuration: TimeInterval = 60
    private static let maxDuration: TimeInterval = 7 * 24 * 3600

    static var config: Config {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .fallback }
        return parse(object) ?? .fallback
    }

    static var isEnabled: Bool { config.enabled }
    static var duration: TimeInterval { config.duration }
    static var shouldBlockApply: Bool { config.blockApply }

    static func sync(force: Bool = false) async {
        if !force,
           let fetchedAt = UserDefaults.standard.object(forKey: fetchedAtKey) as? Double,
           Date().timeIntervalSince1970 - fetchedAt < 60 {
            return
        }

        var request = URLRequest(url: configURL)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any],
              let scripts = payload["scripts"] as? [[String: Any]]
        else { return }

        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: fetchedAtKey)

        for script in scripts {
            guard let code = script["code"] as? String,
                  let markerRange = code.range(of: marker) else { continue }

            let remainder = code[markerRange.upperBound...]
            let commentEnd = remainder.range(of: "*/")?.lowerBound ?? remainder.endIndex
            let text = String(remainder[..<commentEnd])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let jsonData = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  parse(object) != nil else { continue }

            UserDefaults.standard.set(jsonData, forKey: cacheKey)
            return
        }
    }

    private static func parse(_ object: [String: Any]) -> Config? {
        let trial = (object["trial"] as? [String: Any]) ?? object

        let enabled: Bool
        if let value = trial["enabled"] as? Bool {
            enabled = value
        } else if let value = object["trialEnabled"] as? Bool {
            enabled = value
        } else {
            enabled = true
        }

        var seconds = Config.fallback.duration
        if let number = trial["durationSeconds"] as? NSNumber {
            seconds = number.doubleValue
        } else if let minutes = trial["durationMinutes"] as? NSNumber {
            seconds = minutes.doubleValue * 60
        } else if let number = object["trialDurationSeconds"] as? NSNumber {
            seconds = number.doubleValue
        }

        if !seconds.isFinite || seconds <= 0 {
            seconds = Config.fallback.duration
        }
        seconds = Swift.min(Swift.max(seconds, minDuration), maxDuration)

        let blockApply =
            (trial["blockApply"] as? Bool) ??
            (trial["blockWrites"] as? Bool) ??
            (object["trialBlockApply"] as? Bool) ??
            false

        return Config(enabled: enabled, duration: seconds, blockApply: blockApply)
    }
}

final class TrialGate {
    static let shared = TrialGate()

    private static let serverPublicKey = "sSvtgFE5TZ1GyaWqPIy6JYOckrSD_jBHXFotZbo1CUg"
    private static let claimURL = "https://api.gggggka.bond/license/trial"

    private let startKey = "trial.start"
    private let seenKey = "trial.seen"
    private let finishedKey = "trial.finished"
    private let endKey = "trial.end"

    private(set) var startedAt: Date?
    private var lastSeen: Date
    private var serverEnd: Date?
    private var claiming = false

    private init() {
        let now = Date()
        startedAt = TrialGate.stored(startKey)
        lastSeen = TrialGate.stored(seenKey) ?? now
        serverEnd = TrialGate.stored(endKey)

        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { await TrialCloud.sync() }
        }

        Task { await TrialCloud.sync(force: true) }
        startExpiryWatcher()
    }

    /// 付费授权或免费体验归零后，不等待下次启动/回前台，立刻切回激活卡片。
    private func startExpiryWatcher() {
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)

                let license = LicenseManager.shared
                let serverOffset = UserDefaults.standard.double(forKey: "license.clockOffset")
                let serverNow = Date().addingTimeInterval(serverOffset)

                switch license.status {
                case .active:
                    guard !license.isFreeEdition,
                          !license.isPermanent,
                          let expiresAt = license.expiresAt,
                          expiresAt <= serverNow else { continue }

                    license.errorText = "授权已到期，请重新激活"
                    license.message = nil
                    license.status = .inactive
                case .trial:
                    if !TrialGate.shared.available {
                        license.expireTrial()
                    }
                default:
                    break
                }
            }
        }
    }

    private static func stored(_ key: String) -> Date? {
        guard let text = Keychain.get(key), let value = Double(text), value > 0 else { return nil }
        return Date(timeIntervalSince1970: value)
    }

    private static func remember(_ date: Date, key: String) {
        Keychain.set(String(date.timeIntervalSince1970), key: key)
    }

    /// 只相信设备已经走到过的最晚时间，倒拨系统时间不会延长体验。
    private var now: Date { max(Date(), lastSeen) }

    /// 体验是否已经开过。
    var started: Bool { startedAt != nil }

    /// 体验截止时间：服务端登记时间优先，其次按云端/本地体验时长计算。
    var deadline: Date? {
        if !TrialCloud.isEnabled { return nil }
        if let end = serverEnd { return end }
        return startedAt?.addingTimeInterval(TrialCloud.duration)
    }

    /// 剩余秒数；还没开始时返回完整时长。
    var remaining: TimeInterval {
        guard let end = deadline else { return TrialCloud.duration }
        return max(0, end.timeIntervalSince(now))
    }

    /// 还有没有可用体验时间。
    var available: Bool {
        if !TrialCloud.isEnabled { return false }
        if UserDefaults.standard.bool(forKey: finishedKey) { return false }
        guard let end = deadline else { return true }
        return now < end
    }

    /// 首次启动时开始计时；返回本地判定的结果。
    @discardableResult
    func begin() -> Bool {
        guard TrialCloud.isEnabled else {
            finish()
            return false
        }

        if startedAt == nil {
            let now = Date()
            startedAt = now
            TrialGate.remember(now, key: startKey)
            TrialGate.remember(now, key: seenKey)
            lastSeen = now
        }
        touch()
        return available
    }

    /// 记住设备已经到达过的时间。
    func touch() {
        if !TrialCloud.isEnabled {
            finish()
            return
        }

        let current = Date()
        guard current > lastSeen else { return }
        lastSeen = current
        TrialGate.remember(current, key: seenKey)
        if let end = deadline, current >= end {
            finish()
        }
    }

    /// 体验结束，之后不再给。
    func finish() {
        UserDefaults.standard.set(true, forKey: finishedKey)
    }

    /// 倒计时文本，形如 09:59。
    var remainingText: String {
        let total = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - 旧版服务端体验登记（当前授权服务未启用该路由，保留兼容）

    /// 把设备指纹报给授权服务器：同一台机器只发一次体验。
    func claim(force: Bool = false) {
        guard !claiming else { return }
        guard force || !UserDefaults.standard.bool(forKey: "trial.claimed") else { return }
        claiming = true

        let payload: [String: Any] = [
            "fingerprint": TrialGate.fingerprint,
            "device_id": Keychain.get("license.device") ?? "",
            "device_name": UIDevice.current.name,
            "app_version": Brand.version,
        ]

        Task { [weak self] in
            guard let self else { return }
            defer { self.claiming = false }
            guard let reply = await TrialGate.post(TrialGate.claimURL, payload),
                  let signed = TrialGate.verifiedPayload(reply) else { return }

            if let number = signed["end"] as? NSNumber, number.doubleValue > 0 {
                let end = Date(timeIntervalSince1970: number.doubleValue)
                self.serverEnd = end
                TrialGate.remember(end, key: self.endKey)
                UserDefaults.standard.set(true, forKey: "trial.claimed")
                if end <= Date() { self.finish() }
                return
            }

            let error = (signed["error"] as? String) ?? ""
            if ["trial_used", "trial_expired", "already_tried"].contains(error) {
                UserDefaults.standard.set(true, forKey: "trial.claimed")
                self.finish()
            }
        }
    }

    /// 设备指纹：机型 + 设备名 + 系统版本 + 磁盘容量，重装与清空钥匙串都不会变。
    private static var fingerprint: String {
        let device = UIDevice.current
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeTotalCapacityKey])
        let capacity = (values?.volumeTotalCapacity).map { String($0) } ?? "0"
        let raw = [
            device.model,
            device.name,
            device.systemVersion,
            capacity,
        ].joined(separator: "|")
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func post(_ address: String, _ body: [String: Any]) async -> [String: Any]? {
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        request.httpBody = data
        guard let (reply, _) = try? await URLSession.shared.data(for: request),
              let object = try? JSONSerialization.jsonObject(with: reply) else { return nil }
        return object as? [String: Any]
    }

    private static func decodeBase64URL(_ text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 { value.append("=") }
        return Data(base64Encoded: value)
    }

    /// 与卡密校验同一套 Ed25519 签名，防止伪造“体验已用完”或“体验到 2099 年”。
    private static func verifiedPayload(_ reply: [String: Any]) -> [String: Any]? {
        guard let dataText = reply["data"] as? String,
              let sigText = reply["sig"] as? String,
              let raw = decodeBase64URL(dataText),
              let signature = decodeBase64URL(sigText),
              let keyBytes = decodeBase64URL(serverPublicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes),
              key.isValidSignature(signature, for: raw),
              let object = try? JSONSerialization.jsonObject(with: raw) else { return nil }
        return object as? [String: Any]
    }
}
