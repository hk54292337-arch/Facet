// SPDX-License-Identifier: GPL-3.0-only
//
//  ToolsView.swift
//  The Tools home: one row per tool.
//

import SwiftUI

enum RenewReminder {
    struct Config {
        var enabled = true
        var thresholdHours: Double = 48
        var intervalHours: Double = 24
    }

    private static let cloudCacheKey = "trial.cloud.config.v1"

    static func loadConfig() -> Config {
        var config = Config()

        guard let data = UserDefaults.standard.data(forKey: cloudCacheKey),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return config
        }

        let nested = (root["renewReminder"] as? [String: Any])
            ?? (root["licenseReminder"] as? [String: Any])
            ?? [:]

        if let enabled = boolValue(nested["enabled"]) ?? boolValue(root["renewReminderEnabled"]) {
            config.enabled = enabled
        }
        if let hours = numberValue(nested["thresholdHours"]) ?? numberValue(root["renewReminderThresholdHours"]) {
            config.thresholdHours = min(max(hours, 1), 24 * 30)
        }
        if let hours = numberValue(nested["intervalHours"]) ?? numberValue(root["renewReminderIntervalHours"]) {
            config.intervalHours = min(max(hours, 0), 24 * 7)
        }
        return config
    }

    static func shouldShow(
        isActive: Bool,
        expiresAt: Date?,
        isPermanent: Bool,
        isFreeEdition: Bool,
        now: Date,
        config: Config = RenewReminder.loadConfig()
    ) -> (show: Bool, config: Config) {
        guard config.enabled,
              isActive,
              !isPermanent,
              !isFreeEdition,
              let expiresAt else {
            return (false, config)
        }

        let remaining = expiresAt.timeIntervalSince(now)
        guard remaining > 0,
              remaining <= config.thresholdHours * 3600 else {
            return (false, config)
        }

        let expiryStamp = Int(expiresAt.timeIntervalSince1970)
        let lastKey = "license.renewReminder.lastShown.v2.\(expiryStamp)"
        let lastShown = UserDefaults.standard.double(forKey: lastKey)

        if config.intervalHours > 0,
           lastShown > 0,
           now.timeIntervalSince1970 - lastShown < config.intervalHours * 3600 {
            return (false, config)
        }

        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastKey)
        return (true, config)
    }

    static func displayHours(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    private static func numberValue(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        value as? Bool
    }
}

struct ToolsView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var license = LicenseManager.shared
    @State private var showRenew = false
    @State private var reminderThresholdHours: Double = 48

    var body: some View {
        List {
            Section(L("Wallet")) {
                NavigationLink {
                    WalletCardTool()
                } label: {
                    ToolRow(icon: "creditcard", tint: .green,
                            title: L("Wallet Card Face"),
                            detail: L("Replace pass artwork"))
                }
            }

            Section(L("System")) {
                NavigationLink {
                    IconThemeTool()
                } label: {
                    ToolRow(icon: "app.badge.checkmark", tint: .pink,
                            title: L("Custom App Icons"),
                            detail: L("Replace icons & auto-hide originals"))
                }
                NavigationLink {
                    StatusBarTool()
                } label: {
                    ToolRow(icon: "cellularbars", tint: .blue,
                            title: L("Status Bar"),
                            detail: L("Carrier, battery and bars (dual-SIM)"))
                }
                NavigationLink {
                    SpringBoardTool()
                } label: {
                    ToolRow(icon: "switch.2", tint: .indigo,
                            title: L("SpringBoard Tweaks"),
                            detail: L("Hidden preference toggles"))
                }
                NavigationLink {
                    CallToneTool()
                } label: {
                    ToolRow(icon: "phone.badge.waveform", tint: .orange,
                            title: L("Call Recording Tones"),
                            detail: L("Silence the disclosure beeps"))
                }
                NavigationLink {
                    BatteryCheckTool()
                } label: {
                    ToolRow(icon: "battery.100.bolt", tint: .green,
                            title: "电池体检",
                            detail: "真实容量、循环、内阻与历史趋势")
                }
            }

            if FeatureGate.supported {
                Section {
                    NavigationLink {
                        LockWallpaperTool()
                    } label: {
                        ToolRow(icon: "photo.on.rectangle.angled", tint: .cyan,
                                title: "自定义锁屏壁纸",
                                detail: "导入 .tendies 壁纸包并应用")
                    }
                    NavigationLink {
                        KeypadThemeTool()
                    } label: {
                        ToolRow(icon: "circle.grid.3x3", tint: .mint,
                                title: "拨号键盘美化",
                                detail: "导入 .passthm 主题包")
                    }
                    NavigationLink {
                        LockFootnoteTool()
                    } label: {
                        ToolRow(icon: "character.textbox", tint: .brown,
                                title: "锁屏底部签名文字",
                                detail: "在锁屏底部显示自定义文字")
                    }
                } header: {
                    Text("个性化")
                } footer: {
                    Text(FeatureGate.warning)
                }
            }

            Section {
                Button {
                    model.respring()
                } label: {
                    ToolRow(icon: "arrow.triangle.2.circlepath", tint: .purple,
                            title: L("Refresh SpringBoard"),
                            detail: L("Reload the home screen to apply system changes"))
                }
                NavigationLink {
                    LogView()
                } label: {
                    ToolRow(icon: "text.alignleft", tint: .gray,
                            title: L("Session Log"),
                            detail: L("What each operation did"))
                }
            }

            Section {
                HStack {
                    Image(systemName: license.isExpiringSoon ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .foregroundStyle(license.isExpiringSoon ? Color.orange : Color.green)
                    Text("授权状态")
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(license.isPermanent
                             ? "永久有效"
                             : "剩余 \(license.remainingText(at: context.date))")
                            .font(.subheadline)
                            .foregroundStyle(license.isExpiringSoon ? Color.orange : Color.secondary)
                    }
                }

                Button("购卡点我") { license.openShop() }
            }
        }
        .navigationTitle(Brand.name)
        .onAppear {
            Task {
                await TrialCloud.sync()
                let result = RenewReminder.shouldShow(
                    isActive: license.status == .active,
                    expiresAt: license.expiresAt,
                    isPermanent: license.isPermanent,
                    isFreeEdition: license.isFreeEdition,
                    now: license.currentDate
                )
                if result.show {
                    reminderThresholdHours = result.config.thresholdHours
                    showRenew = true
                }
            }
        }
        .alert("授权即将到期", isPresented: $showRenew) {
            Button("购卡点我") { license.openShop() }
            Button("稍后", role: .cancel) {}
        } message: {
            Text("当前授权剩余时间不足 \(RenewReminder.displayHours(reminderThresholdHours)) 小时，到期后应用将无法使用。")
        }
    }
}

struct ToolRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}
