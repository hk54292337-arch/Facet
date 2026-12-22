// SPDX-License-Identifier: GPL-3.0-only
//
//  IconPacksView.swift
//  CoolDesktop
//
//  Icon-pack library: import PNG icons named by Bundle ID, preview them, and
//  apply a whole pack through DesktopIconService.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PacksTab: View {
    @ObservedObject var model: CoolDesktopModel
    @ObservedObject var activation: ActivationManager
    @Binding var isRefreshing: Bool

    @State private var showImporter = false
    @State private var pendingURLs: [URL] = []
    @State private var showNamePrompt = false
    @State private var packName = ""
    @State private var hideOriginal = true
    @State private var packToApply: DesktopIconPack?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    importCard
                    hintCard
                    packList
                }
                .padding(16)
            }
            .background(Color.clear)
            .navigationTitle("图标包")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.png],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    pendingURLs = urls
                    packName = "图标包 \(model.packStore.packs.count + 1)"
                    showNamePrompt = true
                case .failure(let error):
                    model.alertMessage = "选择文件失败：\(error.localizedDescription)"
                    model.offerRefresh = false
                }
            }
            .alert("给图标包起个名字", isPresented: $showNamePrompt) {
                TextField("图标包名称", text: $packName)
                Button("导入") {
                    let urls = pendingURLs
                    pendingURLs = []
                    Task { await importFiles(name: packName, urls: urls) }
                }
                Button("取消", role: .cancel) { pendingURLs = [] }
            } message: {
                Text("已选择 \(pendingURLs.count) 个文件。文件名需为应用 Bundle ID，例如 com.apple.Maps.png。")
            }
            .confirmationDialog(
                "应用「\(packToApply?.name ?? "")」到桌面？",
                isPresented: Binding(
                    get: { packToApply != nil },
                    set: { if !$0 { packToApply = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("替换图标，并隐藏原图标") {
                    let pack = packToApply
                    packToApply = nil
                    guard activation.activated else {
                        model.alertMessage = "请先到「激活」页输入卡密激活，再应用图标包。"
                        model.offerRefresh = false
                        return
                    }
                    if let pack { Task { await model.apply(pack: pack, hideOriginal: true) } }
                }
                Button("替换图标，保留原图标") {
                    let pack = packToApply
                    packToApply = nil
                    guard activation.activated else {
                        model.alertMessage = "请先到「激活」页输入卡密激活，再应用图标包。"
                        model.offerRefresh = false
                        return
                    }
                    if let pack { Task { await model.apply(pack: pack, hideOriginal: false) } }
                }
                Button("取消", role: .cancel) { packToApply = nil }
            } message: {
                Text("将替换 \(packToApply?.icons.count ?? 0) 个图标。替换后需要刷新桌面才会显示。")
            }
        }
    }

    private func importFiles(name: String, urls: [URL]) async {
        var accessed: [URL] = []
        for url in urls {
            if url.startAccessingSecurityScopedResource() { accessed.append(url) }
        }
        defer { accessed.forEach { $0.stopAccessingSecurityScopedResource() } }
        await model.importPack(name: name, urls: urls)
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导入图标包")
                .font(.headline)
                .foregroundStyle(.white)
            Text("从“文件”里选一批 PNG 图标，文件名就是目标应用的 Bundle ID（如 com.apple.Maps.png）。导入后会缩放成 256×256 并保存在本机。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 10) {
                Button {
                    showImporter = true
                } label: {
                    Label("选择 PNG 文件", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.cyan.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.black)
                }
                if model.isMock {
                    Button {
                        model.packStore.addMockPack()
                    } label: {
                        Label("加示例包", systemImage: "wand.and.stars")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var hintCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("怎么知道文件名？")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Text("在「桌面」页点“看布局”，里面列出了当前桌面每个应用的 bundleID；把对应 PNG 改成“bundleID.png”即可。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.68))
        }
        .padding(14)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var packList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("我的图标包")
                .font(.headline)
                .foregroundStyle(.white)

            if model.packStore.packs.isEmpty {
                Text(model.isMock
                     ? "还没有图标包。点“加示例包”可以直接在模拟环境里体验替换流程。"
                     : "还没有图标包。点上方“选择 PNG 文件”导入。")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.vertical, 8)
            } else {
                ForEach(model.packStore.packs) { pack in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(pack.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(pack.icons.count) 个图标")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        HStack(spacing: 8) {
                            ForEach(pack.previewIcons) { item in
                                if let image = UIImage(data: item.pngData) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 42, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                            }
                            Spacer()
                        }
                        HStack(spacing: 10) {
                            Button {
                                if activation.activated {
                                    packToApply = pack
                                } else {
                                    model.alertMessage = "请先到「激活」页输入卡密激活，再应用图标包。"
                                    model.offerRefresh = false
                                }
                            } label: {
                                Text(activation.activated ? "应用到桌面" : "激活后应用")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Color.cyan.opacity(activation.activated ? 0.85 : 0.30), in: Capsule())
                                    .foregroundStyle(.black)
                            }
                            Button(role: .destructive) {
                                model.packStore.delete(pack)
                            } label: {
                                Text("删除")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(.white.opacity(0.10), in: Capsule())
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            Spacer()
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isBusy)
                    }
                    .padding(12)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }
}
