// SPDX-License-Identifier: GPL-3.0-only
//
//  FacetDesktopIconService.swift
//  CoolDesktop
//
//  Adapter over Facet's existing, unmodified icon engine:
//    Sources/Core/IconThemeStore.swift
//    Sources/Core/IconLayout.swift
//    Sources/Core/Hotd0g.swift + Sources/Access/Hotd0gShim.{h,m}
//    Sources/App/NeoSpringView.swift (via RespringBridge)
//
//  This file does not implement or modify any privileged file access; it only
//  calls the public methods already exposed by IconThemeStore.
//

import Foundation

@MainActor
final class FacetDesktopIconService: DesktopIconService {
    private var recordCache: [UUID: ThemedIconRecord] = [:]

    func isSupported() -> Bool {
        // IconThemeStore is part of the target on every supported iOS build.
        // Actual XPC connectivity is reported by the store when an operation
        // runs (and surfaces a signing / Bundle ID mismatch message).
        return true
    }

    func scanApps() async -> [DesktopApp] {
        await Task.detached(priority: .userInitiated) {
            let apps = (try? IconThemeStore.shared.scanHomeScreenApps()) ?? []
            return apps.map { DesktopApp(bundleID: $0.bundleID, displayName: $0.displayName) }
        }.value
    }

    func readDesktopLayout() async throws -> Data {
        let apps = await scanApps()
        let records = loadRecords()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(DesktopLayoutSnapshot(generatedAt: Date(), apps: apps, records: records))
    }

    func loadRecords() -> [DesktopIconRecord] {
        let source = IconThemeStore.shared.loadRecords()
        recordCache = Dictionary(uniqueKeysWithValues: source.map { ($0.id, $0) })
        return source.map(Self.mapRecord)
    }

    func thumbnail(for record: DesktopIconRecord) -> Data? {
        if let cached = recordCache[record.id] {
            return IconThemeStore.shared.thumbnailData(for: cached)
        }
        guard let fresh = IconThemeStore.shared.loadRecords().first(where: { $0.id == record.id }) else {
            return nil
        }
        recordCache[fresh.id] = fresh
        return IconThemeStore.shared.thumbnailData(for: fresh)
    }

    func replaceIcons(pack: DesktopIconPack, hideOriginal: Bool) async -> DesktopApplyResult {
        var succeeded = 0
        var failures: [String] = []
        var logs: [String] = []

        for item in pack.icons {
            let collector = LineCollector(tag: "cool")
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try IconThemeStore.shared.apply(
                        bundleID: item.id,
                        title: item.title,
                        iconPNG: item.pngData,
                        hideOriginal: hideOriginal,
                        log: { collector.add($0) }
                    )
                }.value
                succeeded += 1
                logs.append(contentsOf: collector.snapshot)
            } catch {
                let message = "\(item.id): \(error.localizedDescription)"
                failures.append(message)
                logs.append(contentsOf: collector.snapshot)
                logs.append("[Err] \(message)")
            }
        }

        return DesktopApplyResult(
            total: pack.icons.count,
            succeeded: succeeded,
            failures: failures,
            logs: logs
        )
    }

    func restore(record: DesktopIconRecord) async throws {
        let targetID = record.id
        let targetClip = record.webclipID
        try await Task.detached(priority: .userInitiated) {
            let store = IconThemeStore.shared
            guard let current = store.loadRecords().first(where: { $0.id == targetID && $0.webclipID == targetClip }) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            try store.restore(current, log: { _ in })
        }.value
    }

    func restoreAll() async throws {
        try await Task.detached(priority: .userInitiated) {
            let store = IconThemeStore.shared
            if store.hasLayoutBackup {
                try store.restoreAll(log: { _ in })
            } else {
                for record in store.loadRecords() {
                    try store.restore(record, log: { _ in })
                }
            }
        }.value
    }

    func refreshDesktop() async {
        // RespringBridge is defined in Sources/App/BadgeIntents.swift and is
        // consumed by CoolDesktopRootView, which presents NeoSpringView.
        RespringBridge.request()
    }

    private static func mapRecord(_ record: ThemedIconRecord) -> DesktopIconRecord {
        DesktopIconRecord(
            id: record.id,
            bundleID: record.bundleID,
            webclipID: record.webclipID,
            title: record.title,
            hideOriginal: record.hideOriginal,
            createdAt: record.createdAt
        )
    }
}
