// SPDX-License-Identifier: GPL-3.0-only
//
//  RootView.swift
//  首页：顶部打赏入口 + 工具列表，启动时校验授权（免卡密版直接放行）。
//

import SwiftUI
import UIKit
import Security
import CryptoKit
import CoreImage

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var license = LicenseManager.shared
    @State private var tab = 0
    @State private var showTip = false
    @Environment(\.scenePhase) private var scenePhase

    /// 安装包里带 FreeEdition.txt 时即为免卡密版。
    private var isFreeEdition: Bool {
        Bundle.main.url(forResource: "FreeEdition", withExtension: "txt") != nil
    }

    var body: some View {
        Group {
            switch license.status {
            case .checking:
                ProgressView()
                    .controlSize(.large)
            case .inactive:
                ActivationView()
            case .active, .trial:
                mainTabs
            }
        }
        .task { await license.start() }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            TrialGate.shared.touch()
            if license.status == .trial, !TrialGate.shared.available {
                license.expireTrial()
                return
            }
            Task { await license.refreshIfNeeded() }
        }
        .fullScreenCover(isPresented: $model.isRespringing) {
            NeoSpringView()
        }
        .onAppear {
            if RespringBridge.consumePending() {
                model.respring()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .facetTriggerRespring)) { _ in
            _ = RespringBridge.consumePending()
            model.respring()
        }
    }

    /// 免费体验倒计时；只有未激活的首次安装会显示。
    @ViewBuilder private var trialBar: some View {
        if license.status == .trial {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let gate = TrialGate.shared
                HStack(spacing: 8) {
                    Image(systemName: "gift.fill")
                    Text(gate.available ? "免费体验剩余 " + gate.remainingText : "免费体验已结束")
                        .monospacedDigit()
                    Spacer(minLength: 8)
                    Button("输入卡密") { license.status = .inactive }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(!gate.available)
                }
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .onAppear { gate.touch() }
                .onChange(of: gate.available) { value in
                    guard !value else { return }
                    DispatchQueue.main.async { license.expireTrial() }
                }
            }
        }
    }

    private var mainTabs: some View {
        TabView(selection: $tab) {
            NavigationStack { ToolsView() }
                .tabItem { Label(L("Tools"), systemImage: "square.grid.2x2") }
                .tag(0)
            NavigationStack { BackupsView() }
                .tabItem { Label(L("Backups"), systemImage: "clock.arrow.circlepath") }
                .tag(1)
        }
        .tint(.blue)
        .safeAreaInset(edge: .top, spacing: 0) { UpdateBanner() }
        .onReceive(NotificationCenter.default.publisher(for: .facetShowTip)) { _ in
            showTip = true
        }
        .overlay(alignment: .bottom) { trialBar }
        .task { await model.bootstrap() }
        .sheet(isPresented: $showTip) {
            TipView()
        }
    }

    /// 顶端的打赏入口。
    private var tipBar: some View {
        Button {
            showTip = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("打赏作者辛苦了")
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                    Text("1元起 · 请作者喝口水")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.thinMaterial)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 打赏

struct TipView: View {
    @Environment(\.dismiss) private var dismiss

    /// 微信个人收款码里编码的内容，作为赞赏码缺位时的傅底。
    private static let payload = "wxp://f2f0zN7DpVFCEMOiu0oIvyd3IbtbONEnDdKLB_THhw1h89E"

    private static let tierLabels: [(String, String)] = [
        ("1元", "矿泉水"),
        ("3元", "百岁山"),
        ("5元", "娃哈哈"),
        ("20元", "大桶灌水"),
        ("50元", "一箱牛奶"),
        ("100元", "再生父母"),
    ]

    @State private var picked = 0
    @State private var savedOnce = UserDefaults.standard.bool(forKey: "tip.saved")

    private var pickedAmount: String {
        guard picked >= 0, picked < TipView.tierLabels.count else { return "" }
        return TipView.tierLabels[picked].0
    }

    private var hintText: String {
        "已选中 " + pickedAmount + "：点下面按钮 → 微信扫一扫 → 相册 → 选最近一张"
    }

    private func openWeChat() {
        let schemes = ["weixin://scanqrcode", "weixin://dl/scan", "weixin://"]
        for text in schemes {
            if let url = URL(string: text), UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return
            }
        }
    }

    private func saveTipImage() {
        if let image = tipImage() {
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        }
    }

    /// 赞赏码（打包在 Resources/tipcode.b64 里），解码失败时退回系统生成二维码。
    private func tipImage() -> UIImage? {
        if let url = Bundle.main.url(forResource: "tipcode", withExtension: "b64"),
           let text = try? String(contentsOf: url, encoding: .utf8),
           let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
           let image = UIImage(data: data) {
            return image
        }
        return makeQRCode()
    }

    private func makeQRCode() -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(TipView.payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Text("打赏作者辛苦了")
                        .font(.title3)
                        .fontWeight(.bold)
                    Text("请作者喝口水，多少都是心意")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(0..<TipView.tierLabels.count, id: \.self) { index in
                            Button {
                                picked = index
                            } label: {
                                VStack(spacing: 2) {
                                    Text(TipView.tierLabels[index].0)
                                        .font(.headline)
                                    Text(TipView.tierLabels[index].1)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(Color(uiColor: .secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(picked == index ? Color.orange : Color.clear, lineWidth: 2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let image = tipImage() {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 230)
                            .padding(12)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    Text(hintText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("点下面按钮时会把这张码存到相册（只存一张），首次会弹照片权限，点允许即可")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        if !savedOnce {
                            saveTipImage()
                            savedOnce = true
                            UserDefaults.standard.set(true, forKey: "tip.saved")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { openWeChat() }
                        } else {
                            openWeChat()
                        }
                    } label: {
                        Text("打开微信扫一扫")
                            .fontWeight(.semibold)
                            .frame(maxWidth: 230)
                            .padding(.vertical, 11)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.02, green: 0.70, blue: 0.20))

                    Button {
                        saveTipImage()
                    } label: {
                        Text("再存一次图片到相册")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    Text("纯属自愿支持，不打赏也能正常使用全部功能")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle("打赏作者")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

/// App icon rendered as a small rounded logo for headers.
struct BrandMark: View {
    var size: CGFloat = 44
    var body: some View {
        Image("AppMark")
            .resizable()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - 激活页

struct ActivationView: View {
    @StateObject private var license = LicenseManager.shared
    @State private var code = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: 24)

                BrandMark(size: 78)
                    .padding(.bottom, 14)

                Text(Brand.name)
                    .font(.title2.bold())

                Text("首次使用需要输入卡密激活")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                    .padding(.bottom, 26)

                VStack(alignment: .leading, spacing: 10) {
                    TextField("请输入卡密", text: $code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { submit() }
                        .padding(14)
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color(uiColor: .separator), lineWidth: 0.5)
                        )

                    if let error = license.errorText {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: submit) {
                        HStack {
                            if license.busy { ProgressView().tint(.white) }
                            Text(license.busy ? "激活中…" : "激活")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(license.busy || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 24)

                Spacer()

                if TrialGate.shared.started, TrialGate.shared.available {
                    Button("继续免费体验") { license.status = .trial }
                        .font(.subheadline.weight(.medium))
                        .padding(.bottom, 8)
                }

                Button("购卡点我") { license.openShop() }
                    .font(.subheadline.weight(.medium))
                    .padding(.bottom, 28)
            }
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { focused = true }
            .alert("提示", isPresented: Binding(
                get: { license.message != nil && license.status == .inactive },
                set: { if !$0 { license.message = nil } }
            )) {
                Button("知道了", role: .cancel) { license.message = nil }
            } message: {
                Text(license.message ?? "")
            }
        }
    }

    private func submit() {
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        focused = false
        Task { await license.activate(value) }
    }
}

// MARK: - 授权管理

@MainActor
final class LicenseManager: ObservableObject {
    static let shared = LicenseManager()

    enum Status { case checking, trial, inactive, active }

    @Published var status: Status = Bundle.main.url(forResource: "FreeEdition", withExtension: "txt") != nil ? .active : .checking
    @Published var message: String?
    @Published var errorText: String?
    @Published var busy = false
    @Published var expiresAt: Date? = Bundle.main.url(forResource: "FreeEdition", withExtension: "txt") != nil ? Date(timeIntervalSince1970: 4_100_000_000) : nil
    @Published var planName: String = Bundle.main.url(forResource: "FreeEdition", withExtension: "txt") != nil ? "免费版" : ""

    private let serverPublicKey = "sSvtgFE5TZ1GyaWqPIy6JYOckrSD_jBHXFotZbo1CUg"
    private let baseURL = "https://api.gggggka.bond/license"
    private let tokenKey = "license.token"
    private let deviceKey = "license.device"
    private let cacheKey = "license.expires"
    private var lastVerifyAt = Date.distantPast

    var isPermanent: Bool {
        guard let date = expiresAt else { return false }
        return date.timeIntervalSince1970 > 4_000_000_000
    }

    var isExpiringSoon: Bool {
        guard !isPermanent, let date = expiresAt else { return false }
        let left = date.timeIntervalSince(currentDate)
        return left > 0 && left <= 48 * 3600
    }

    /// 用服务器时间校正本机时钟，防止用户回拨时间延长授权。
    var currentDate: Date { Date().addingTimeInterval(clockOffset) }

    private var clockOffset: TimeInterval {
        get { UserDefaults.standard.double(forKey: "license.clockOffset") }
        set { UserDefaults.standard.set(newValue, forKey: "license.clockOffset") }
    }

    private func decodeBase64URL(_ text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 { value.append("=") }
        return Data(base64Encoded: value)
    }

    /// 校验服务器 Ed25519 签名，返回签名内的权威字段。
    private func verifiedPayload(_ reply: [String: Any]) -> [String: Any]? {
        guard let dataText = reply["data"] as? String,
              let sigText = reply["sig"] as? String,
              let raw = decodeBase64URL(dataText),
              let signature = decodeBase64URL(sigText),
              let keyBytes = decodeBase64URL(serverPublicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes) else { return nil }
        guard key.isValidSignature(signature, for: raw),
              let object = try? JSONSerialization.jsonObject(with: raw),
              let payload = object as? [String: Any] else { return nil }
        return payload
    }

    private func applyServerClock(_ reply: [String: Any]) {
        guard let ts = reply["ts"] as? NSNumber else {
            if let t = reply["time"] as? NSNumber {
                clockOffset = t.doubleValue - Date().timeIntervalSince1970
            }
            return
        }
        clockOffset = ts.doubleValue - Date().timeIntervalSince1970
    }

    var deviceID: String {
        if let value = Keychain.get(deviceKey), !value.isEmpty { return value }
        let value = UUID().uuidString
        Keychain.set(value, key: deviceKey)
        return value
    }

    func remainingText(at date: Date) -> String {
        if isPermanent { return "永久" }
        guard let expiry = expiresAt else { return "0 分" }
        let seconds = Int(max(0, expiry.timeIntervalSince(currentDate)))
        if seconds <= 0 { return "0 分" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时 \(minutes) 分" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分" }
        return "\(minutes) 分 \(seconds % 60) 秒"
    }

    /// 体验到期或主动激活，回到激活页。
    func expireTrial() {
        TrialGate.shared.finish()
        expiresAt = nil
        planName = "免费体验"
        errorText = "免费体验已结束，输入卡密即可继续使用"
        status = .inactive
    }

    func start() async {
        // 免卡密版本：安装包里带 FreeEdition.txt 时直接放行。
        if isFreeEdition {
            expiresAt = Date(timeIntervalSince1970: 4_100_000_000)
            planName = "免费版"
            status = .active
            return
        }
        guard let token = Keychain.get(tokenKey) else {
            if TrialGate.shared.begin() {
                planName = "免费体验"
                status = .trial
            } else {
                expireTrial()
            }
            return
        }
        await verify(token: token)
    }

    /// 免卡密版由 start() 直接放行，这里保留给付费构建用。
    var isFreeEdition: Bool {
        Bundle.main.url(forResource: "FreeEdition", withExtension: "txt") != nil
    }

    func refreshIfNeeded() async {
        guard status == .active, let token = Keychain.get(tokenKey) else { return }
        guard Date().timeIntervalSince(lastVerifyAt) > 300 else { return }
        await verify(token: token)
    }

    func activate(_ raw: String) async {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            errorText = "请输入卡密"
            return
        }
        busy = true
        errorText = nil
        defer { busy = false }

        do {
            let response = try await post("/activate", [
                "code": code,
                "device_id": deviceID,
                "device_name": UIDevice.current.name,
                "app_version": Brand.version,
            ])
            guard let reply = verifiedPayload(response) else {
                errorText = "授权校验失败（响应签名无效），请更新到最新版本"
                return
            }
            applyServerClock(reply)
            if let ok = reply["ok"] as? Bool, ok {
                if let token = reply["token"] as? String { Keychain.set(token, key: tokenKey) }
                apply(reply)
                lastVerifyAt = Date()
                status = .active
                message = nil
            } else {
                errorText = friendly(reply)
            }
        } catch {
            errorText = "网络异常，请检查网络后重试"
        }
    }

    private func verify(token: String) async {
        do {
            let response = try await post("/verify", ["token": token, "device_id": deviceID])
            guard let reply = verifiedPayload(response) else {
                Keychain.del(tokenKey)
                expiresAt = nil
                status = .inactive
                message = "授权校验失败（响应签名无效），请更新到最新版本"
                return
            }
            applyServerClock(reply)
            if let ok = reply["ok"] as? Bool, ok {
                apply(reply)
                lastVerifyAt = Date()
                status = .active
                message = nil
            } else {
                let code = (reply["error"] as? String) ?? ""
                if ["invalid_token", "revoked", "expired", "device_mismatch"].contains(code) {
                    Keychain.del(tokenKey)
                    expiresAt = nil
                    status = .inactive
                    message = (reply["message"] as? String) ?? "授权已失效，请重新激活"
                } else {
                    fallback()
                }
            }
        } catch {
            fallback()
        }
    }

    private func fallback() {
        if let cached = UserDefaults.standard.object(forKey: cacheKey) as? Double {
            let expiry = Date(timeIntervalSince1970: cached)
            if expiry > currentDate {
                expiresAt = expiry
                status = .active
                return
            }
        }
        status = .inactive
        message = "暂时无法连接服务器校验授权，请检查网络后重新激活"
    }

    private func apply(_ reply: [String: Any]) {
        if let number = reply["expires_at"] as? NSNumber {
            let date = Date(timeIntervalSince1970: number.doubleValue)
            expiresAt = date
            UserDefaults.standard.set(number.doubleValue, forKey: cacheKey)
        }
        if let plan = reply["plan"] as? String { planName = plan }
    }

    private func friendly(_ reply: [String: Any]) -> String {
        let code = (reply["error"] as? String) ?? ""
        switch code {
        case "invalid_code": return "卡密不存在，请检查是否输错"
        case "expired": return "该卡密在本设备上的有效期已结束，请续费"
        case "bound_other_device": return "该卡密已绑定其他设备，换机请联系客服解绑"
        case "rate_limited": return "尝试次数过多，请 10 分钟后再试"
        case "not_sold": return "该卡密尚未售出，请先购买"
        case "card_busy": return "该卡密正在下单占用，请稍后再试"
        case "bad_request": return "卡密格式不正确，请重新输入"
        default:
            return (reply["message"] as? String) ?? "激活失败，请稍后重试"
        }
    }

    private func post(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: baseURL + path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: request)
        let object = try JSONSerialization.jsonObject(with: data)
        return (object as? [String: Any]) ?? [:]
    }

    func openShop() {
        // 免卡密版没有卡密可买，不再跳转购买页。
        if isFreeEdition { return }
        guard let url = URL(string: "https://gggggka.bond") else { return }
        UIApplication.shared.open(url)
    }
}

// MARK: - 钥匙串

enum Keychain {
    private static let service = "com.huami.facet.license"

    static func set(_ value: String, key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func del(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

extension Notification.Name {
    static let facetShowTip = Notification.Name("facetShowTip")
}
