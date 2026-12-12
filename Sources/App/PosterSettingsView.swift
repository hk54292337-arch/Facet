// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterSettingsView.swift
//  Mirrors Erosion's "壁纸设置" page: shows the PosterBoard container path and
//  offers the three provider resets (Collections / MercuryPoster / Videos) that
//  PosterBoard needs when a custom wallpaper does not show up.
//

import SwiftUI

struct PosterSettingsView: View {
    @State private var container = ""
    @State private var locating = false
    @State private var busy = false
    @State private var note: String?

    private var store: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PosterBoard", isDirectory: true)
    }

    var body: some View {
        List {
            Section {
                if container.isEmpty {
                    Text("尚未连接 PosterBoard 容器").foregroundStyle(.secondary)
                } else {
                    Text(container).font(.footnote).textSelection(.enabled)
                }
                Button(container.isEmpty ? "定位容器" : "重新获取路径") { locate(force: true) }
                    .disabled(locating || busy)
            } header: {
                Label("PosterBoard", systemImage: "photo")
            } footer: {
                Text("写入壁纸前需要拿到 com.apple.PosterBoard 的数据目录。")
            }

            Section {
                Button("清空已导入列表") { clearImported() }
                Button("重置壁纸合集 (Collections)", role: .destructive) { reset([.wpKit]) }
                Button("重置水星壁纸 (MercuryPoster)", role: .destructive) { reset([.mercury]) }
                Button("重置视频壁纸 (Videos)", role: .destructive) { reset([.photos]) }
            } header: {
                Label("数据管理", systemImage: "loupe")
            } footer: {
                Text("如果应用自定义壁纸后无法正常显示，可尝试重置上方任意对应类型的壁纸扩展缓存。")
            }
        }
        .navigationTitle("壁纸设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if container.isEmpty { locate(force: false) } }
        .disabled(busy)
        .overlay { if busy || locating { ProgressView().controlSize(.large) } }
        .alert("壁纸设置", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(note ?? "")
        }
    }

    private func locate(force: Bool) {
        guard !locating else { return }
        locating = true
        Task.detached(priority: .userInitiated) {
            let path = CrossContainer.locate(identifier: PosterBoardEngine.containerID) ?? ""
            await MainActor.run {
                locating = false
                container = path
                if force {
                    note = path.isEmpty ? "没有找到 PosterBoard 容器。" : "已获取路径。"
                }
            }
        }
    }

    private func clearImported() {
        let fm = FileManager.default
        let children = (try? fm.contentsOfDirectory(at: store, includingPropertiesForKeys: nil)) ?? []
        var removed = 0
        for child in children where child.lastPathComponent != "packages.json" {
            if (try? fm.removeItem(at: child)) != nil { removed += 1 }
        }
        try? Data("[]".utf8).write(to: store.appendingPathComponent("packages.json"), options: .atomic)
        note = "已清空 \(removed) 个已导入的壁纸包。"
    }

    private func reset(_ targets: [PBTarget]) {
        guard container.isEmpty == false else {
            note = "尚未连接 PosterBoard 容器。"
            locate(force: true)
            return
        }
        busy = true
        let path = container
        Task.detached(priority: .userInitiated) {
            let result = Result { try PosterBoardEngine.reset(targets, container: path) }
            await MainActor.run {
                busy = false
                switch result {
                case .success:
                    note = "已重置。重新应用壁纸后再让 PosterBoard 重开一次。"
                case .failure(let error):
                    note = "重置失败：\(error.localizedDescription)"
                }
            }
        }
    }
}
