import SwiftUI
import UIKit

// MARK: - 集中配置

enum SiriLLMConfig {
    static let repositoryURL = URL(string: "https://github.com/SirilLM/siri-llm")!
    static let usageURL = URL(string: "https://github.com/SirilLM/siri-llm/blob/main/docs/USAGE.md")!
    static let author = "baby"
    static let licenseName = "MIT"

    enum ProxyApp: String, CaseIterable, Identifiable {
        case shadowrocket
        case surge
        case loon
        case stash
        case quantumultX

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .shadowrocket: return "Shadowrocket（小火箭）"
            case .surge: return "Surge"
            case .loon: return "Loon"
            case .stash: return "Stash"
            case .quantumultX: return "Quantumult X"
            }
        }

        var shortName: String {
            switch self {
            case .shadowrocket: return "小火箭"
            case .surge: return "Surge"
            case .loon: return "Loon"
            case .stash: return "Stash"
            case .quantumultX: return "Quantumult X"
            }
        }

        var icon: String {
            switch self {
            case .shadowrocket: return "paperplane.fill"
            case .surge: return "bolt.fill"
            case .loon: return "wind"
            case .stash: return "tray.full.fill"
            case .quantumultX: return "q.circle.fill"
            }
        }

        var requirement: String {
            switch self {
            case .shadowrocket: return "需 2.2.78+；整套脚本测试中"
            case .surge: return "文字回答已真机验证"
            case .loon: return "文字回答已真机验证"
            case .stash: return "覆写参数需 5.0+"
            case .quantumultX: return "远程重写导入已验证"
            }
        }

        var moduleURL: String {
            switch self {
            case .shadowrocket:
                return "https://raw.githubusercontent.com/SirilLM/siri-llm/main/Siri.LLM.shadowrocket.sgmodule"
            case .surge:
                return "https://raw.githubusercontent.com/SirilLM/siri-llm/main/Siri.LLM.sgmodule"
            case .loon:
                return "https://raw.githubusercontent.com/SirilLM/siri-llm/main/Siri.LLM.lpx"
            case .stash:
                return "https://raw.githubusercontent.com/SirilLM/siri-llm/main/Siri.LLM.stoverride"
            case .quantumultX:
                return "https://raw.githubusercontent.com/SirilLM/siri-llm/main/Siri.LLM.quanx.conf"
            }
        }

        var urlScheme: String {
            switch self {
            case .shadowrocket: return "shadowrocket"
            case .surge: return "surge"
            case .loon: return "loon"
            case .stash: return "stash"
            case .quantumultX: return "quantumult-x"
            }
        }

        var manualSteps: [String] {
            switch self {
            case .shadowrocket:
                return ["打开小火箭「配置」页", "进入「模块」并点击右上角 +", "选择「来自 URL」", "粘贴模块链接并保存", "启用刚添加的 Siri 大模型模块"]
            case .surge:
                return ["打开 Surge 首页", "进入「模块」", "选择「安装新模块」", "粘贴模块链接并安装", "安装后启用模块"]
            case .loon:
                return ["打开 Loon「设置」", "进入「插件」并选择添加插件", "粘贴模块链接并保存", "启用 Siri 大模型插件"]
            case .stash:
                return ["打开 Stash「覆写」页", "选择安装覆写或从 URL 下载", "粘贴模块链接并安装", "启用覆写；参数功能需 Stash 5.0+"]
            case .quantumultX:
                return ["打开 Quantumult X「设置」", "进入「重写」", "选择添加远程重写", "粘贴模块链接并保存", "启用该远程重写资源"]
            }
        }

        func importURL() -> URL? {
            let encodedModule = Self.percentEncode(moduleURL)
            switch self {
            case .shadowrocket:
                return URL(string: "shadowrocket://install?module=\(encodedModule)")
            case .surge:
                return URL(string: "surge:///install-module?url=\(encodedModule)")
            case .loon:
                return URL(string: "loon://import?plugin=\(encodedModule)")
            case .stash:
                return URL(string: "stash://install-override?url=\(encodedModule)")
            case .quantumultX:
                let resource = "\(moduleURL), tag=Siri大模型"
                let json: [String: Any] = ["rewrite_remote": [resource]]
                guard let data = try? JSONSerialization.data(withJSONObject: json),
                      let jsonString = String(data: data, encoding: .utf8) else { return nil }
                return URL(string: "https://quantumult.app/x/open-app/add-resource?remote-resource=\(Self.percentEncode(jsonString))")
            }
        }

        static func percentEncode(_ value: String) -> String {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        }
    }

    struct FAQItem: Identifiable {
        let id = UUID()
        let question: String
        let answer: String
    }

    static let mitmSteps = [
        "在所选代理软件中开启 MITM / HTTPS 解密。",
        "生成并安装 CA 证书。",
        "打开 iOS「设置 → 通用 → 关于本机 → 证书信任设置」，完全信任该证书。",
        "回到代理软件并保持代理开启。"
    ]

    static let faqs: [FAQItem] = [
        .init(question: "点击一键导入没反应", answer: "先确认代理软件为支持版本；若仍无跳转，使用「复制模块链接」，按手动教程添加。小火箭需 2.2.78 或更高版本。"),
        .init(question: "模块没有添加成功", answer: "进入代理软件的模块、插件、覆写或远程重写列表，确认资源已下载并启用；必要时重新复制链接手动添加。"),
        .init(question: "设置里找不到「千问」", answer: "本流程面向 iOS 27.3 国行千问 Siri。请确认系统版本、地区和千问入口；MITM 与证书未信任时也可能无法正常拦截设置页跳转。"),
        .init(question: "Siri 回答仍然是千问", answer: "确认模块已启用、MITM 和证书信任已完成、代理软件正在运行，并使用「问千问……」唤起。模型、API Key 或网络未配置时也会回退或报错。"),
        .init(question: "模型返回报错", answer: "进入「iOS 设置 → 千问 → 反馈与申诉」打开 siri-llm 面板，使用测试连接查看原因；检查模型名、API Key、账户余额和中转地址。")
    ]
}

// MARK: - 首页入口

struct SiriLLMEntryRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.purple, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("Siri 大模型")
                    .foregroundStyle(.primary)
                Text("把千问换成 GPT / Claude / Gemini")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    SiriLLMTag(text: "iOS 27.3")
                    SiriLLMTag(text: "需代理软件")
                }
                .padding(.top, 1)
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct SiriLLMTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.12), in: Capsule(style: .continuous))
    }
}

// MARK: - 详情页

struct SiriLLMAssistantView: View {
    @AppStorage("siriLLM.selectedProxy") private var proxyRaw = SiriLLMConfig.ProxyApp.shadowrocket.rawValue
    @AppStorage("siriLLM.importConfirmed") private var importConfirmed = false
    @AppStorage("siriLLM.importedEnabled") private var importedEnabled = false
    @AppStorage("siriLLM.mitmEnabled") private var mitmEnabled = false
    @AppStorage("siriLLM.certTrusted") private var certTrusted = false
    @AppStorage("siriLLM.proxyRunning") private var proxyRunning = false
    @AppStorage("siriLLM.modelConfigured") private var modelConfigured = false
    @AppStorage("siriLLM.lastImportAt") private var lastImportAt: Double = 0
    @AppStorage("siriLLM.pendingImportConfirm") private var pendingImportConfirm = false

    @Environment(\.scenePhase) private var scenePhase
    @State private var detectedApps: [String: Bool] = [:]
    @State private var showManualGuide = false
    @State private var showImportResultAlert = false
    @State private var didLeaveForImport = false
    @State private var copiedLink = false

    private var proxy: SiriLLMConfig.ProxyApp {
        SiriLLMConfig.ProxyApp(rawValue: proxyRaw) ?? .shadowrocket
    }

    private var allChecksPassed: Bool {
        importedEnabled && mitmEnabled && certTrusted && proxyRunning && modelConfigured
    }

    private var statusText: String {
        if allChecksPassed { return "已完成引导" }
        if importConfirmed || importedEnabled || lastImportAt > 0 { return "已导入待配置" }
        return "未开始"
    }

    private var statusColor: Color {
        if allChecksPassed { return .green }
        if importConfirmed || importedEnabled || lastImportAt > 0 { return .orange }
        return .secondary
    }

    var body: some View {
        List {
            statusSection
            proxySection
            importSection
            checklistSection
            modelSettingsSection
            testSection
            licenseSection
        }
        .navigationTitle("Siri 大模型")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refreshInstalledApps() }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                refreshInstalledApps()
                if didLeaveForImport && pendingImportConfirm {
                    showImportResultAlert = true
                    didLeaveForImport = false
                }
            case .inactive, .background:
                if pendingImportConfirm { didLeaveForImport = true }
            @unknown default:
                break
            }
        }
        .alert("模块导入成功了吗？", isPresented: $showImportResultAlert) {
            Button("已成功") { confirmImportSuccess() }
            Button("没反应，查看手动教程") {
                pendingImportConfirm = false
                didLeaveForImport = false
                showManualGuide = true
            }
        }
        .sheet(isPresented: $showManualGuide) {
            SiriLLMManualGuideView(proxy: proxy)
        }
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: allChecksPassed ? "checkmark.seal.fill" : "wand.and.stars")
                    .font(.title3)
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusText)
                        .font(.headline)
                    Text("已选：\(proxy.displayName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if lastImportAt > 0 {
                        Text("最后导入尝试：\(Date(timeIntervalSince1970: lastImportAt).formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.vertical, 2)
        } footer: {
            Text("实际换模型需 iOS 27.3 国行千问 Siri。使用时需开启代理软件和 MITM；关闭模块或代理后恢复千问。本页只做安装与配置引导，不会在本 App 内运行代理。")
        }
    }

    private var proxySection: some View {
        Section {
            ForEach(SiriLLMConfig.ProxyApp.allCases) { app in
                Button {
                    proxyRaw = app.rawValue
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: app.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(proxyRaw == app.rawValue ? Color.accentColor : Color.secondary,
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.displayName).foregroundStyle(.primary)
                            Text(app.requirement)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if proxyRaw == app.rawValue {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("第一步：选择代理软件")
        } footer: {
            if detectedApps[proxy.urlScheme] == false {
                Text("当前未检测到 \(proxy.shortName)。未安装、URL Scheme 未声明或系统限制都可能导致检测失败；仍可复制链接并按手动教程操作。")
            } else {
                Text("选择会自动保存在本机。不同代理软件的模块格式不同，请使用对应链接。")
            }
        }
    }

    private var importSection: some View {
        Section {
            Button {
                importToSelectedProxy()
            } label: {
                Label("一键导入到\(proxy.shortName)", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button {
                copyModuleLink()
            } label: {
                Label(copiedLink ? "已复制模块链接" : "复制模块链接",
                      systemImage: copiedLink ? "checkmark" : "link")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            Button {
                showManualGuide = true
            } label: {
                Label("手动导入教程", systemImage: "book")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        } header: {
            Text("第二步：导入模块")
        } footer: {
            Text("一键跳转失败时会展示手动教程。导入后请回到本页确认，并在代理软件中启用模块。")
        }
    }

    private var checklistSection: some View {
        Section {
            Toggle(isOn: $importedEnabled) {
                checklistText("已导入并启用模块")
            }
            Toggle(isOn: $mitmEnabled) {
                checklistText("已开启 MITM / HTTPS 解密")
            }
            Toggle(isOn: $certTrusted) {
                checklistText("已安装并完全信任 CA 证书")
            }
            Toggle(isOn: $proxyRunning) {
                checklistText("代理软件已开启")
            }
            Toggle(isOn: $modelConfigured) {
                checklistText("已在 siri-llm 面板填写模型和 API Key")
            }
        } header: {
            Text("第三步：完成检查")
        } footer: {
            Text("清单仅保存在本机，用于记录你的配置进度；本 App 无法读取代理软件内部状态，因此不会显示“运行正常”。")
        }
    }

    private func checklistText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var modelSettingsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                stepText(1, "先完成 MITM、证书信任并保持代理开启。")
                stepText(2, "打开 iOS「设置 → 千问 → 反馈与申诉」，进入 siri-llm 设置面板。")
                stepText(3, "在面板中选择服务商，填写模型名和 API Key，并点击测试连接。")
                stepText(4, "保存后面板配置会保存在代理软件的本地存储中。")
            }
            .padding(.vertical, 4)

            Link(destination: SiriLLMConfig.usageURL) {
                Label("查看官方图文使用说明", systemImage: "safari")
            }
        } header: {
            Text("第四步：模型设置")
        } footer: {
            Text("API Key 只应填写在 siri-llm 设置面板或代理模块参数中。本 App 不提供 Key 输入框，也不会收集、保存或上传你的 API Key。")
        }
    }

    private var testSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("开启代理后唤起 Siri，说：")
                    .font(.subheadline)
                Text("“问千问，帮我写一段……”")
                    .font(.subheadline.weight(.semibold))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("首次响应可能需要等待模型返回；若失败，回答中通常会显示具体错误。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 3)
        } header: {
            Text("第五步：测试")
        }

        Section {
            ForEach(SiriLLMConfig.faqs) { item in
                DisclosureGroup {
                    Text(item.answer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                } label: {
                    Text(item.question)
                        .font(.subheadline)
                }
            }
        } header: {
            Text("常见问题")
        }
    }

    private var licenseSection: some View {
        Section {
            Link(destination: SiriLLMConfig.repositoryURL) {
                HStack {
                    Label("打开 siri-llm 仓库", systemImage: "link")
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("siri-llm 为 \(SiriLLMConfig.licenseName) 协议，作者：\(SiriLLMConfig.author)。")
                Text("仓库：SirilLM/siri-llm。模块同时包含 @nsnanocat/util（Apache-2.0）等第三方代码，许可以原仓库 LICENSE/NOTICE 为准。")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } header: {
            Text("开源许可")
        }
    }

    private func stepText(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Color.accentColor, in: Circle())
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refreshInstalledApps() {
        let schemes = SiriLLMConfig.ProxyApp.allCases.map { $0.urlScheme }
        for scheme in schemes {
            guard let url = URL(string: "\(scheme)://") else { continue }
            detectedApps[scheme] = UIApplication.shared.canOpenURL(url)
        }
    }

    private func importToSelectedProxy() {
        lastImportAt = Date().timeIntervalSince1970
        pendingImportConfirm = true
        didLeaveForImport = false

        guard let url = proxy.importURL() else {
            pendingImportConfirm = false
            showManualGuide = true
            return
        }

        UIApplication.shared.open(url, options: [:]) { success in
            DispatchQueue.main.async {
                if !success {
                    pendingImportConfirm = false
                    showManualGuide = true
                }
            }
        }
    }

    private func copyModuleLink() {
        UIPasteboard.general.string = proxy.moduleURL
        copiedLink = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            copiedLink = false
        }
    }

    private func confirmImportSuccess() {
        importedEnabled = true
        importConfirmed = true
        pendingImportConfirm = false
        didLeaveForImport = false
    }
}

// MARK: - 手动教程

private struct SiriLLMManualGuideView: View {
    let proxy: SiriLLMConfig.ProxyApp
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        UIPasteboard.general.string = proxy.moduleURL
                        copied = true
                    } label: {
                        Label(copied ? "已复制模块链接" : "复制 \(proxy.shortName) 模块链接",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                } header: {
                    Text(proxy.displayName)
                }

                Section("导入步骤") {
                    ForEach(Array(proxy.manualSteps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Color.accentColor, in: Circle())
                            Text(step)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("统一配置 MITM 与证书") {
                    ForEach(Array(SiriLLMConfig.mitmSteps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Color.orange, in: Circle())
                            Text(step)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("手动导入教程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
