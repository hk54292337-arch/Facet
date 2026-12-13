// SPDX-License-Identifier: GPL-3.0-only
//
//  TrialGate.swift
//  First-install one-hour free trial.
//
//  The trial anchors on the very first launch and lives in the keychain, so
//  deleting the app does not hand out a second hour. Only the wall clock the
//  device has already reached is trusted, so moving the clock backwards does
//  not extend the trial either.
//

import Foundation

final class TrialGate {
    static let shared = TrialGate()

    /// 一小时体验。
    static let duration: TimeInterval = 3600

    private let startKey = "trial.start"
    private let seenKey = "trial.seen"
    private let finishedKey = "trial.finished"

    private(set) var startedAt: Date?
    private var lastSeen: Date

    private init() {
        let now = Date()
        startedAt = TrialGate.stored(startKey)
        lastSeen = TrialGate.stored(seenKey) ?? now
    }

    private static func stored(_ key: String) -> Date? {
        guard let text = Keychain.get(key), let value = Double(text), value > 0 else { return nil }
        return Date(timeIntervalSince1970: value)
    }

    /// 体验是否已经开过。
    var started: Bool { startedAt != nil }

    /// 剩余秒数；还没开始时返回完整时长。
    var remaining: TimeInterval {
        guard let start = startedAt else { return TrialGate.duration }
        let now = max(Date(), lastSeen)
        return max(0, start.addingTimeInterval(TrialGate.duration).timeIntervalSince(now))
    }

    /// 还有没有可用体验时间。
    var available: Bool {
        !UserDefaults.standard.bool(forKey: finishedKey) && remaining > 0
    }

    /// 首次启动时开始计时；返回是否还有体验时间。
    @discardableResult
    func begin() -> Bool {
        if startedAt == nil {
            let now = Date()
            startedAt = now
            Keychain.set(String(now.timeIntervalSince1970), key: startKey)
            Keychain.set(String(now.timeIntervalSince1970), key: seenKey)
            lastSeen = now
        }
        touch()
        return available
    }

    /// 记住设备已经到达过的时间。
    func touch() {
        let now = Date()
        guard now > lastSeen else { return }
        lastSeen = now
        Keychain.set(String(now.timeIntervalSince1970), key: seenKey)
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

    /// 是否已经激活过卡密（激活后不再显示体验条）。
    var needsBar: Bool {
        (startedAt != nil) && !UserDefaults.standard.bool(forKey: finishedKey)
    }
}
