// SPDX-License-Identifier: GPL-3.0-only
//
//  CoolDesktopRootView.swift
//  CoolDesktop
//
//  App-level shell and Home tab. Presents Facet's existing NeoSpringView for
//  the desktop refresh flow (the same cover Facet uses in RootView).
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CoolDesktopRootView: View {
    @StateObject private var model = CoolDesktopModel()
    @StateObject private var activation = ActivationManager()
    @StateObject private var store = StoreManager()
    @State private var isRefreshing = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.08, blue: 0.20), Color(red: 0.10, green: 0.16, blue: 0.34)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            TabView {
                HomeTab(model: model, activation: activation, isRefreshing: $isRefreshing)
                    .tabItem { Label("桌面", systemImage: "square.grid.2x2.fill") }

                PacksTab(model: model, activation: activation, isRefreshing: $isRefreshing)
                    .tabItem { Label("图标包", systemImage: "square.stack.3d.up.fill") }

                StoreTab(model: model, store: store, activation: activation)
                    .tabItem { Label("仓库", systemImage: "bag.fill") }

                ActivationTab(activation: activation)
                    .tabItem { Label("激活", systemImage: "key.fill") }

                AboutTab(isMock: model.isMock)
                    .tabItem { Label("关于", systemImage: "info.circle.fill") }
            }
            .tint(Color(red: 0.42, green: 0.78, blue: 1.0))
            .preferredColorScheme(.dark)
        }
        .task {
            await model.refresh()
        }
        .fullScreenCover(isPresented: $isRefreshing) {
            NeoSpringView()
        }
        .alert("提示", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.dismissAlert() } }
        )) {
            if model.offerRefresh {
                Button("立即刷新桌面") {
                    model.dismissAlert()
                    isRefreshing = true
                }
            }
            Button("好", role: .cancel) { model.dismissAlert() }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .onAppear {
            if RespringBridge.consumePending() {
                isRefreshing = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .facetTriggerRespring)) { _ in
            _ = RespringBridge.consumePending()
            isRefreshing = true
        }
    }
}

// MARK: - Home

private struct HomeTab: View {
    @ObservedObject var model: CoolDesktopModel
    @ObservedObject var activation: ActivationManager
    @Binding var isRefreshing: Bool
    @State private var showLayout = false
    @State private var layoutText = ""
    @State private var confirmRestoreAll = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    serviceCard
                    if !activation.activated { lockBanner }
                    actionRow
                    themedSection
                }
                .padding(16)
            }
            .background(Color.clear)
            .navigationTitle("酷桌面")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.isBusy)
                }
            }
            .overlay {
                if model.isBusy { busyOverlay }
            }
            .sheet(isPresented: $showLayout) { layoutSheet }
            .confirmationDialog("还原全部图标？", isPresented: $confirmRestoreAll, titleVisibility: .visible) {
                Button("还原全部", role: .destructive) {
                    Task { await model.restoreAll() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会移除所有已替换的图标，并在有备份时恢复原始桌面布局。")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("你的桌面，换个样子")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text("挑一个图标包，一键替换桌面图标；不满意随时还原。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.72))
        }
    }

    private var serviceCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu")
                .font(.title3)
                .foregroundStyle(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text("图标服务：\(model.serviceName)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text("已替换 \(model.records.count) 个 · 桌面应用 \(model.apps.count) 个")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
            }
            Spacer()
            Button {
                Task {
                    layoutText = await model.layoutSnapshotText()
                    showLayout = true
                }
            } label: {
                Text("看布局")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.12), in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var lockBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
            Text("输入卡密激活后可替换图标。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            Button {
                isRefreshing = true
            } label: {
                Label("立即刷新桌面", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.cyan.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.black)
            }
            Button(role: .destructive) {
                confirmRestoreAll = true
            } label: {
                Label("全部还原", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.white)
            }
            .disabled(model.records.isEmpty || model.isBusy)
        }
        .buttonStyle(.plain)
    }

    private var themedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("已替换的图标")
                .font(.headline)
                .foregroundStyle(.white)

            if model.records.isEmpty {
                Text("还没有替换任何图标。到「图标包」里导入 PNG 图标后点“应用到桌面”。")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.vertical, 8)
            } else {
                ForEach(model.records) { record in
                    HStack(spacing: 12) {
                        if let data = model.service.thumbnail(for: record), let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(.white.opacity(0.15))
                                .frame(width: 44, height: 44)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(record.bundleID)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("还原") {
                            Task { await model.restore(record: record) }
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white)
                    }
                    .padding(10)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .tint(.white)
                Text(model.busyText)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var layoutSheet: some View {
        NavigationStack {
            ScrollView {
                Text(layoutText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("当前桌面布局（JSON）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showLayout = false }
                }
            }
        }
    }
}

// MARK: - Activation

private struct ActivationTab: View {
    @ObservedObject var activation: ActivationManager

    var body: some View {
        NavigationStack {
            Form {
                Section("设备") {
                    LabeledContent("设备标识", value: activation.deviceID)
                    LabeledContent("状态", value: activation.statusText)
                }

                Section {
                    TextField("输入卡密，例如 COOL-TEST", text: $activation.code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button {
                        Task { await activation.activate() }
                    } label: {
                        HStack {
                            if activation.busy { ProgressView() }
                            Text(activation.busy ? "正在验证…" : "激活")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(activation.busy)
                    if activation.activated {
                        Button("退出当前激活", role: .destructive) {
                            activation.deactivate()
                        }
                    }
                } header: {
                    Text("卡密激活")
                } footer: {
                    Text(activation.isTestMode
                         ? "当前为本地测试模式：激活服务器地址未配置，仅接受测试码 \(ActivationManager.testCode)。在 Info.plist 的 CoolDesktopActivationURL 填入你的发卡站地址后即可在线验证。"
                         : "激活服务器：\(activation.serverBaseURL)")
                }

                Section("在线验证设置") {
                    TextField("https://你的发卡站域名", text: $activation.serverBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
            }
            .navigationTitle("激活")
        }
    }
}

// MARK: - About

private struct AboutTab: View {
    let isMock: Bool

    var body: some View {
        NavigationStack {
            List {
                Section("酷桌面 CoolDesktop") {
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    LabeledContent("图标服务", value: isMock ? "Mock" : "Facet IconThemeStore")
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "-")
                }
                Section("开源声明") {
                    Text("本应用基于 Facet（GPL-3.0）修改。界面改为「酷桌面」，图标替换能力复用 Facet 原有实现（IconThemeStore / Hotd0g / NeoSpring）。")
                        .font(.footnote)
                    Link("Facet 上游仓库", destination: URL(string: "https://github.com/huami1314/Facet")!)
                }
            }
            .navigationTitle("关于")
        }
    }
}

// MARK: - Helpers

extension View {
    @ViewBuilder
    func hideKeyboardOnTap() -> some View {
        self.onTapGesture {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }
}
