// SPDX-License-Identifier: GPL-3.0-only
//
//  StoreView.swift
//  CoolDesktop
//
//  「图标仓库」页：远程图标包目录；付费包需在发卡站购买卡密后回 App 解锁。
//  仓库地址 / 发卡站地址均为预留配置位，可在本页填写。
//

import SwiftUI

struct StoreTab: View {
    @ObservedObject var model: CoolDesktopModel
    @ObservedObject var store: StoreManager
    @ObservedObject var activation: ActivationManager

    @State private var unlockTarget: StorePack?
    @State private var unlockCode = ""
    @State private var showUnlockPrompt = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !activation.activated { activationHint }
                    configCard
                    uploadEntryCard
                    catalogSection
                }
                .padding(16)
            }
            .background(Color.clear)
            .navigationTitle("图标仓库")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.loadCatalog() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(store.loading)
                }
            }
            .alert("输入图标包卡密", isPresented: Binding(
                get: { showUnlockPrompt },
                set: { if !$0 { showUnlockPrompt = false; unlockTarget = nil } }
            )) {
                TextField("图标包卡密", text: $unlockCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("解锁并导入") {
                    let pack = unlockTarget
                    let code = unlockCode
                    unlockCode = ""
                    unlockTarget = nil
                    if let pack { Task { await doUnlock(pack: pack, code: code) } }
                }
                Button("取消", role: .cancel) { unlockTarget = nil }
            } message: {
                Text("请先在发卡站购买「\(unlockTarget?.name ?? "")」的图标包卡密，再回到这里输入解锁。")
            }
            .task {
                if store.packs.isEmpty { await store.loadCatalog() }
            }
        }
        .alert("提示", isPresented: Binding(
            get: { store.noticeMessage != nil },
            set: { if !$0 { store.noticeMessage = nil } }
        )) {
            Button("好", role: .cancel) { store.noticeMessage = nil }
        } message: {
            Text(store.noticeMessage ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("付费图标仓库")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text("免费图标包可直接获取；付费图标包需在发卡站购买卡密，回这里解锁后才能导入使用。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.72))
        }
    }

    private var activationHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill").foregroundStyle(.orange)
            Text("解锁 / 导入图标包前需要先激活酷桌面（「激活」页输入 App 卡密）。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var configCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("接口预留设置", systemImage: "slider.horizontal.3")
                .font(.headline)
                .foregroundStyle(.white)
            Text("这里预留了「图标仓库地址」和「发卡站地址」两个位置，正式上线填成你自己的地址即可。也可以改 Info.plist 的 CoolDesktopIconRepoURL / CoolDesktopShopURL。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))
            field(title: "图标仓库地址（服务器基地址，例如 https://你的域名）", placeholder: "https://your-server.com", text: $store.repoBaseURL)
            field(title: "发卡站地址（用户购买图标包卡密的商品页）", placeholder: "https://shop.example.com/product/cooldesktop", text: $store.shopURL)
            Button {
                store.saveSettings()
                Task { await store.loadCatalog() }
            } label: {
                Label("保存并刷新仓库", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.cyan.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func field(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.7))
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.footnote)
                .padding(10)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(.white)
        }
    }

    private var uploadEntryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("作者上传入口（预留）", systemImage: "arrow.up.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Text("配置好图标仓库地址后，点下面按钮打开作者后台：在浏览器里填管理密码即可上传图标包（PNG 文件名 = Bundle ID）、给图标包生成专属卡密。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))
            Button {
                openAdminPage()
            } label: {
                Text(store.adminPageURL == nil ? "配置仓库地址后可打开作者后台" : "打开作者后台上传图标")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.white.opacity(store.adminPageURL == nil ? 0.06 : 0.14), in: Capsule())
                    .foregroundStyle(.white.opacity(store.adminPageURL == nil ? 0.45 : 0.9))
            }
            .buttonStyle(.plain)
            .disabled(store.adminPageURL == nil)
        }
        .padding(14)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("仓库图标包").font(.headline).foregroundStyle(.white)
            if !store.isConfigured {
                Text("图标仓库地址还没配置。在上面「接口预留设置」里填入你的仓库服务器地址，保存后即可加载图标包。")
                    .font(.footnote).foregroundStyle(.white.opacity(0.6)).padding(.vertical, 8)
            } else if store.loading && store.packs.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("正在加载图标仓库…").font(.footnote).foregroundStyle(.white.opacity(0.7))
                }.padding(.vertical, 12)
            } else if let error = store.errorText, store.packs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                    Button("重试") { Task { await store.loadCatalog() } }
                        .font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.white.opacity(0.12), in: Capsule()).foregroundStyle(.white)
                }
                .padding(12)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if store.packs.isEmpty {
                Text("图标仓库里还没有上架的图标包。作者可通过服务器 /admin 后台上传。")
                    .font(.footnote).foregroundStyle(.white.opacity(0.6)).padding(.vertical, 8)
            } else {
                ForEach(store.packs) { pack in packCard(pack) }
            }
        }
    }

    private func packCard(_ pack: StorePack) -> some View {
        let unlocked = store.isUnlocked(pack)
        let inLibrary = model.packStore.packs.contains { $0.remoteID == pack.id }
        let busy = store.busyPackID == pack.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                coverView(for: pack)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(pack.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text(pack.displayPrice)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(pack.isPaid ? Color.orange.opacity(0.85) : Color.green.opacity(0.75), in: Capsule())
                            .foregroundStyle(.black)
                    }
                    if let summary = pack.summary, !summary.isEmpty {
                        Text(summary).font(.caption).foregroundStyle(.white.opacity(0.68)).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        if let author = pack.author, !author.isEmpty { Text("作者：\(author)") }
                        if let count = pack.iconCount { Text("\(count) 个图标") }
                        if pack.isPaid {
                            Text(unlocked ? "已解锁" : "需购买解锁").foregroundStyle(unlocked ? .green : .orange)
                        } else {
                            Text("免费").foregroundStyle(.green)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if busy {
                    ProgressView().tint(.white)
                    Text(unlocked ? "正在下载图标包…" : "正在解锁…")
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                } else if !unlocked {
                    if pack.isPaid {
                        pillButton("去发卡站购买", primary: false) { openShopPage() }
                        pillButton("输入卡密解锁", primary: true) { requestUnlock(pack) }
                    } else {
                        pillButton("免费获取并导入", primary: true) { requestUnlock(pack) }
                    }
                } else {
                    if inLibrary {
                        Label("已在我的图标包", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(.green)
                        pillButton("重新下载", primary: false) { Task { await doReimport(pack) } }
                    } else {
                        pillButton(pack.isPaid ? "下载到图标包" : "免费获取并导入", primary: true) { requestUnlock(pack) }
                    }
                }
                Spacer()
            }
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func pillButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(primary ? Color.cyan.opacity(0.85) : Color.white.opacity(0.14), in: Capsule())
                .foregroundStyle(primary ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func coverView(for pack: StorePack) -> some View {
        if let url = store.coverURL(for: pack) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                coverPlaceholder
            }
            .frame(width: 62, height: 62)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            coverPlaceholder.frame(width: 62, height: 62)
        }
    }

    private var coverPlaceholder: some View {
        ZStack {
            LinearGradient(colors: [.cyan.opacity(0.55), .blue.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.white.opacity(0.9))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Actions

    private func requestUnlock(_ pack: StorePack) {
        guard activation.activated else {
            store.noticeMessage = "请先到「激活」页输入 App 激活卡密，再解锁图标包。"
            return
        }
        if pack.isPaid && !store.isUnlocked(pack) {
            unlockCode = ""
            unlockTarget = pack
            showUnlockPrompt = true
        } else {
            Task {
                if pack.isPaid { await doReimport(pack) } else { await doUnlock(pack: pack, code: "") }
            }
        }
    }

    private func doUnlock(pack: StorePack, code: String) async {
        let error = await store.unlockAndImport(pack: pack, code: code, udid: activation.deviceID, packStore: model.packStore)
        if let error { store.noticeMessage = error } else { await model.refresh() }
    }

    private func doReimport(_ pack: StorePack) async {
        let error = await store.reimport(pack: pack, udid: activation.deviceID, packStore: model.packStore)
        if let error { store.noticeMessage = error }
    }

    private func openShopPage() {
        guard let url = store.shopPageURL else {
            store.noticeMessage = "尚未配置发卡站地址。请在「接口预留设置」填入你的发卡站购买页地址，买家付款后输入商家发给他的图标包卡密即可解锁。"
            return
        }
        UIApplication.shared.open(url)
    }

    private func openAdminPage() {
        guard let url = store.adminPageURL else {
            store.noticeMessage = "请先配置图标仓库地址。"
            return
        }
        UIApplication.shared.open(url)
    }
}
