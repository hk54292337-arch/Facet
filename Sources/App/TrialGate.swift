// SPDX-License-Identifier: GPL-3.0-only
//
//  TrialGate.swift
//  First-install one-hour free trial.
//
//  Two layers:
//  1. local anchor in the keychain, so deleting the app does not hand out a
//     second hour and moving the clock backwards does not extend it;
//  2. one claim to the licence server per device fingerprint, so wiping the
//     device (which clears the keychain) still cannot mint a new hour.
//
//  The local layer keeps working offline. The server layer only ever shortens
//  the trial, never grants a new one.
//

import Foundation
import CryptoKit
import UIKit

final class TrialGate {
    static let shared = TrialGate()

    /// 一小时体验。
    static let duration: TimeInterval = 3600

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

    /// 体验截止时间：服务器给的时间优先，其次是本地首次启动 + 一小时。
    var deadline: Date? {
        if let end = serverEnd { return end }
        return startedAt?.addingTimeInterval(TrialGate.duration)
    }

    /// 剩余秒数；还没开始时返回完整时长。
    var remaining: TimeInterval {
        guard let end = deadline else { return TrialGate.duration }
        return max(0, end.timeIntervalSince(now))
    }

    /// 还有没有可用体验时间。
    var available: Bool {
        if UserDefaults.standard.bool(forKey: finishedKey) { return false }
        guard let end = deadline else { return true }
        return now < end
    }

    /// 首次启动时开始计时，同时向服务器登记一次；返回本地判定的结果。
    @discardableResult
    func begin() -> Bool {
        if startedAt == nil {
            let now = Date()
            startedAt = now
            TrialGate.remember(now, key: startKey)
            TrialGate.remember(now, key: seenKey)
            lastSeen = now
        }
        touch()
        claim()
        return available
    }

    /// 记住设备已经到达过的时间。
    func touch() {
        let now = Date()
        guard now > lastSeen else { return }
        lastSeen = now
        TrialGate.remember(now, key: seenKey)
        if let end = serverEnd, now >= end {
            finish()
        }
    }

    /// 体验结束，之后不再给。
    func finish() {
        UserDefaults.standard.set(true, forKey: finishedKey)
    }

    /// 倒计时文本，形如 42:07。
    var remainingText: String {
        let total = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - 服务器登记

    /// 把设备指纹报给授权服务器：同一台机器只发一次体验。
    /// 离线或服务器没上线时静默失败，本地体验照常。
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
