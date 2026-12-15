import Foundation

enum RenewReminder {
    struct Config {
        var enabled = true
        var thresholdHours: Double = 48
        var intervalHours: Double = 24
    }

    private static let cloudCacheKey = "trial.cloud.config.v1"

    static var config: Config {
        guard let data = UserDefaults.standard.data(forKey: cloudCacheKey),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Config()
        }

        let nested = (root["renewReminder"] as? [String: Any])
            ?? (root["licenseReminder"] as? [String: Any])
            ?? [:]

        var value = Config()
        if let enabled = bool(nested["enabled"]) ?? bool(root["renewReminderEnabled"]) {
            value.enabled = enabled
        }
        if let hours = number(nested["thresholdHours"]) ?? number(root["renewReminderThresholdHours"]) {
            value.thresholdHours = min(max(hours, 1), 24 * 30)
        }
        if let hours = number(nested["intervalHours"]) ?? number(root["renewReminderIntervalHours"]) {
            value.intervalHours = min(max(hours, 0), 24 * 7)
        }
        return value
    }

    static var thresholdText: String {
        let value = config.thresholdHours
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    @MainActor
    static func shouldShow(license: LicenseManager) async -> Bool {
        await TrialCloud.sync()

        let settings = config
        guard settings.enabled,
              license.status == .active,
              !license.isPermanent,
              !license.isFreeEdition,
              let expiresAt = license.expiresAt else {
            return false
        }

        let now = license.currentDate
        let remaining = expiresAt.timeIntervalSince(now)
        guard remaining > 0,
              remaining <= settings.thresholdHours * 3600 else {
            return false
        }

        let expiryStamp = Int(expiresAt.timeIntervalSince1970)
        let lastKey = "license.renewReminder.lastShown.v2.\(expiryStamp)"
        let lastShown = UserDefaults.standard.double(forKey: lastKey)

        if settings.intervalHours > 0,
           lastShown > 0,
           now.timeIntervalSince1970 - lastShown < settings.intervalHours * 3600 {
            return false
        }

        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastKey)
        return true
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func bool(_ value: Any?) -> Bool? {
        value as? Bool
    }
}
