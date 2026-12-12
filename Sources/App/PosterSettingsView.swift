// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterSettingsView.swift
//  PosterBoard maintenance. The store reset moves PosterBoard's whole store
//  aside so the next launch rebuilds every provider from the system bundles;
//  removal only touches descriptors this app wrote.
//

import SwiftUI

struct PosterSettingsView: View {
    @State private var container = ""
    @State private var locating = false
    @State private var busy = false
    @State private var note: String?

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
                Button {
                    resetStore()
                } label: {
                    Label("彻底重置壁纸存储（重建全部壁纸）", systemImage: "exclamationmark.arrow.circlepath")
                }
                .disabled(busy)

                Button {
                    rebuild()
                } label: {
                    Label("重建壁纸合集（不动存储）", systemImage: "arrow.clockwise")
                }
                .disabled(busy)

                Button(role: .destructive) {
                    removeMine()
                } label: {
                    Label("删除本 App 写入的壁纸", systemImage: "trash")
                }
                .disabled(busy)
            } header: {
                Label("修复", systemImage: "wrench.and.screwdriver")
            } footer: {
                Text("背景图库全黑或空白时，先点「彻底重置壁纸存储」，它会自动打开 PosterBoard，再到后台把它上滑关闭。删除只清本 App 写过的那几个壁纸。")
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

    /// Moves PosterBoard's whole store aside so the next launch rebuilds every
    /// provider from the system bundles. This is the only way back when the
    /// gallery shows blank or black cards.
    private func resetStore() {
        guard container.isEmpty == false else {
            note = "尚未连接 PosterBoard 容器。"
            locate(force: true)
            return
        }
        busy = true
        let root = container + "/Library/Application Support/PRBPosterExtensionDataStore"
        let backup = container + "/Library/Application Support/PRBPosterExtensionDataStore.bak"
        let containerPath = container
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            _ = CrossContainer.grant(containerPath)
            _ = CrossContainer.grant(root)
            try? fm.removeItem(atPath: backup)
            var moved = true
            do {
                try fm.moveItem(atPath: root, toPath: backup)
            } catch {
                moved = false
            }
            let launched = PosterBoardLauncher.open()
            await MainActor.run {
                busy = false
                if moved {
                    note = launched
                        ? "已把旧壁纸存储移走并打开 PosterBoard，等它重建完成后到后台把它上滑关闭。"
                        : "已把旧壁纸存储移走，请手动打开 PosterBoard 再关掉。"
                } else {
                    note = "移动存储失败：请确认容器路径已获取、权限正常，再试一次。"
                }
            }
        }
    }

    private func rebuild() {
        busy = true
        Task.detached(priority: .userInitiated) {
            let ok = PosterCollections.rebuild()
            await MainActor.run {
                busy = false
                let launched = PosterBoardLauncher.open()
                if ok {
                    note = launched
                        ? "已重建壁纸集合并打开 PosterBoard，请到后台把它上滑关闭。"
                        : "已重建壁纸集合，但没能自动打开 PosterBoard，请手动打开再关掉。"
                } else {
                    note = launched
                        ? "系统没有暴露 IPSettingsUtilities，已直接打开 PosterBoard，请到后台把它上滑关闭。"
                        : "系统没有暴露 IPSettingsUtilities，也没能打开 PosterBoard。"
                }
            }
        }
    }

    private func removeMine() {
        busy = true
        Task.detached(priority: .userInitiated) {
            let removed = PosterMarks.removeAllApplied()
            await MainActor.run {
                busy = false
                note = "已删除本 App 写入的 \(removed) 个壁纸。"
            }
        }
    }
}
