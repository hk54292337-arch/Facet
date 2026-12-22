// SPDX-License-Identifier: GPL-3.0-only
//
//  DesktopIconService.swift
//  CoolDesktop
//
//  Stable interface between the CoolDesktop UI / business layer and the
//  existing Facet icon engine. FacetDesktopIconService adapts Facet's
//  IconThemeStore; MockDesktopIconService is used for previews, simulator and
//  unit-style testing without touching system files.
//

import Foundation

// MARK: - Value types shared with the UI

struct DesktopApp: Identifiable, Codable, Hashable, Sendable {
    let bundleID: String
    let displayName: String

    var id: String { bundleID }
}

struct DesktopIconItem: Identifiable, Codable, Hashable, Sendable {
    /// Bundle identifier of the app being themed, e.g. com.tencent.xin.
    let id: String
    var title: String
    var pngData: Data
}

struct DesktopIconPack: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var icons: [DesktopIconItem]
    let createdAt: Date
    /// 来自「图标仓库」的图标包会记录远端 pack id，用于去重更新；本机导入的为 nil。
    var remoteID: String? = nil

    var previewIcons: [DesktopIconItem] { Array(icons.prefix(4)) }
}

struct DesktopIconRecord: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let bundleID: String
    let webclipID: String
    let title: String
    let hideOriginal: Bool
    let createdAt: Date
}

struct DesktopApplyResult: Sendable {
    let total: Int
    let succeeded: Int
    let failures: [String]
    let logs: [String]

    var isSuccess: Bool { failures.isEmpty && succeeded == total }
}

struct DesktopLayoutSnapshot: Codable, Sendable {
    let generatedAt: Date
    let apps: [DesktopApp]
    let records: [DesktopIconRecord]
}

// MARK: - Service interface

@MainActor
protocol DesktopIconService: AnyObject {
    /// Whether the current device / signing environment can be used.
    func isSupported() -> Bool

    /// Ask SpringBoard for the current Home Screen app list.
    func scanApps() async -> [DesktopApp]

    /// Serialise a snapshot of the current desktop layout (apps + themed icons).
    func readDesktopLayout() async throws -> Data

    /// Themed icon records currently installed by this app.
    func loadRecords() -> [DesktopIconRecord]

    /// PNG thumbnail stored for a themed icon record, if available.
    func thumbnail(for record: DesktopIconRecord) -> Data?

    /// Apply every icon in a pack. Each icon is committed independently; a
    /// failure keeps earlier records restorable and is returned in `failures`.
    func replaceIcons(pack: DesktopIconPack, hideOriginal: Bool) async -> DesktopApplyResult

    /// Restore one app's original icon.
    func restore(record: DesktopIconRecord) async throws

    /// Restore all icons and the original layout backup when one exists.
    func restoreAll() async throws

    /// Ask the app shell to run the built-in SpringBoard refresh (NeoSpring).
    func refreshDesktop() async
}

// MARK: - Mock implementation (simulator / preview / UI review)

@MainActor
final class MockDesktopIconService: DesktopIconService {
    private var apps: [DesktopApp] = [
        DesktopApp(bundleID: "com.apple.Maps", displayName: "地图 · Maps"),
        DesktopApp(bundleID: "com.apple.mobilesafari", displayName: "Safari"),
        DesktopApp(bundleID: "com.apple.mobilecal", displayName: "日历 · Calendar"),
        DesktopApp(bundleID: "com.apple.camera", displayName: "相机 · Camera"),
        DesktopApp(bundleID: "com.apple.Photos", displayName: "照片 · Photos"),
    ]
    private var records: [DesktopIconRecord] = []
    private var thumbnails: [UUID: Data] = [:]

    func isSupported() -> Bool { true }

    func scanApps() async -> [DesktopApp] { apps }

    func readDesktopLayout() async throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(DesktopLayoutSnapshot(generatedAt: Date(), apps: apps, records: records))
    }

    func loadRecords() -> [DesktopIconRecord] { records }

    func thumbnail(for record: DesktopIconRecord) -> Data? { thumbnails[record.id] }

    func replaceIcons(pack: DesktopIconPack, hideOriginal: Bool) async -> DesktopApplyResult {
        var logs: [String] = []
        var failures: [String] = []
        var succeeded = 0
        for item in pack.icons {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard apps.contains(where: { $0.bundleID == item.id }) else {
                failures.append("\(item.id): 当前桌面未找到这个应用")
                continue
            }
            if let idx = records.firstIndex(where: { $0.bundleID == item.id }) {
                records.remove(at: idx)
            }
            let record = DesktopIconRecord(
                id: UUID(),
                bundleID: item.id,
                webclipID: UUID().uuidString.replacingOccurrences(of: "-", with: ""),
                title: item.title,
                hideOriginal: hideOriginal,
                createdAt: Date()
            )
            records.insert(record, at: 0)
            thumbnails[record.id] = item.pngData
            succeeded += 1
            logs.append("mock: 已替换 \(item.id) → \(item.title)")
        }
        return DesktopApplyResult(total: pack.icons.count, succeeded: succeeded, failures: failures, logs: logs)
    }

    func restore(record: DesktopIconRecord) async throws {
        records.removeAll { $0.id == record.id }
        thumbnails.removeValue(forKey: record.id)
    }

    func restoreAll() async throws {
        records.removeAll()
        thumbnails.removeAll()
    }

    func refreshDesktop() async {
        // Mock has nothing to refresh.
    }
}
