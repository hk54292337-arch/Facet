// SPDX-License-Identifier: GPL-3.0-only
//
//  CoolDesktopModel.swift
//  CoolDesktop
//
//  Thin view model around DesktopIconService + IconPackStore. Keeps all UI
//  state (busy, logs, alerts, refresh prompt) out of the views.
//

import Foundation
import SwiftUI

@MainActor
final class CoolDesktopModel: ObservableObject {
    let service: DesktopIconService
    let packStore: IconPackStore

    @Published var records: [DesktopIconRecord] = []
    @Published var apps: [DesktopApp] = []
    @Published var isBusy = false
    @Published var busyText = ""
    @Published var logs: [String] = []
    @Published var alertMessage: String?
    @Published var offerRefresh = false
    @Published var isMock: Bool

    init(packStore: IconPackStore = IconPackStore()) {
        let mock = ProcessInfo.processInfo.environment["COOL_MOCK"] == "1"
        self.isMock = mock
        if mock {
            self.service = MockDesktopIconService()
        } else {
            self.service = FacetDesktopIconService()
        }
        self.packStore = packStore
        self.records = self.service.loadRecords()
    }

    var serviceName: String {
        isMock ? "Mock（模拟数据）" : "Facet IconThemeStore"
    }

    func refresh() async {
        apps = await service.scanApps()
        records = service.loadRecords()
    }

    func importPack(name: String, urls: [URL]) async {
        guard !isBusy else { return }
        isBusy = true
        busyText = "正在读取图标文件…"
        defer { isBusy = false }
        do {
            let pack = try await packStore.importPack(name: name, urls: urls)
            alertMessage = "已导入图标包「\(pack.name)」，共 \(pack.icons.count) 个图标。"
            offerRefresh = false
        } catch {
            alertMessage = "导入失败：\(error.localizedDescription)"
            offerRefresh = false
        }
    }

    func apply(pack: DesktopIconPack, hideOriginal: Bool = true) async {
        guard !isBusy else { return }
        isBusy = true
        busyText = "正在替换图标（共 \(pack.icons.count) 个）…"
        logs = []
        defer { isBusy = false }
        let result = await service.replaceIcons(pack: pack, hideOriginal: hideOriginal)
        logs = result.logs
        records = service.loadRecords()
        if result.isSuccess {
            alertMessage = "已替换 \(result.succeeded)/\(result.total) 个图标。点“立即刷新桌面”让图标显示出来。"
            offerRefresh = true
        } else {
            var text = "替换完成 \(result.succeeded)/\(result.total)，失败 \(result.failures.count) 个：\n"
            text += result.failures.prefix(3).joined(separator: "\n")
            if result.failures.count > 3 { text += "\n…" }
            alertMessage = text
            offerRefresh = result.succeeded > 0
        }
    }

    func restore(record: DesktopIconRecord) async {
        guard !isBusy else { return }
        isBusy = true
        busyText = "正在还原 \(record.title)…"
        defer { isBusy = false }
        do {
            try await service.restore(record: record)
            records = service.loadRecords()
            alertMessage = "已还原「\(record.title)」，点“立即刷新桌面”生效。"
            offerRefresh = true
        } catch {
            alertMessage = "还原失败：\(error.localizedDescription)"
            offerRefresh = false
        }
    }

    func restoreAll() async {
        guard !isBusy else { return }
        isBusy = true
        busyText = "正在还原全部图标…"
        defer { isBusy = false }
        do {
            try await service.restoreAll()
            records = service.loadRecords()
            alertMessage = "全部图标已还原，点“立即刷新桌面”生效。"
            offerRefresh = true
        } catch {
            alertMessage = "还原失败：\(error.localizedDescription)"
            offerRefresh = false
        }
    }

    func refreshDesktop() async {
        await service.refreshDesktop()
    }

    func layoutSnapshotText() async -> String {
        do {
            let data = try await service.readDesktopLayout()
            return String(data: data, encoding: .utf8) ?? "无法解码布局数据"
        } catch {
            return "读取布局失败：\(error.localizedDescription)"
        }
    }

    func dismissAlert() {
        alertMessage = nil
        offerRefresh = false
    }
}
