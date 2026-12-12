// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterSettingsView.swift
//  PosterBoard maintenance. Only two safe actions live here: rebuild the system
//  collections (Erosion / Pocket Poster "Reset Collections") and delete the
//  wallpapers this app itself wrote. A provider's descriptors folder also holds
//  the system wallpapers, so it is never wiped wholesale.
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
                    rebuild()
                } label: {
                    Label("恢复系统壁纸（重建集合）", systemImage: "arrow.clockwise")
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
                Text("系统壁纸不见了就点「恢复系统壁纸」，然后到后台关掉自动打开的 PosterBoard。删除只清本 App 写过的那几个壁纸，不会碰系统自带的。")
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
