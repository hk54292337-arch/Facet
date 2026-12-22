// SPDX-License-Identifier: GPL-3.0-only
//
//  IconPackStore.swift
//  CoolDesktop
//
//  Local storage for user-imported icon packs. A pack is a set of PNG icons
//  named after the target app's Bundle ID (e.g. com.apple.Maps.png), reusing
//  Facet's existing IconImport reader for downsampling and validation.
//

import Foundation
import SwiftUI
import UIKit

@MainActor
final class IconPackStore: ObservableObject {
    @Published var packs: [DesktopIconPack] = []

    private let fm = FileManager.default
    private let directoryName = "CoolDesktop"

    private var baseDirectory: URL {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(directoryName, isDirectory: true)
    }

    private var storeURL: URL {
        baseDirectory.appendingPathComponent("packs.json")
    }

    init() {
        load()
    }

    private func ensureDirectory() {
        if !fm.fileExists(atPath: baseDirectory.path) {
            try? fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        }
    }

    func load() {
        guard let data = try? Data(contentsOf: storeURL) else {
            packs = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        packs = (try? decoder.decode([DesktopIconPack].self, from: data)) ?? []
    }

    private func persist() {
        ensureDirectory()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(packs) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    /// Import one or more PNG files selected from Files. File names must be
    /// valid Bundle IDs (same convention as Facet's IconBatchView).
    func importPack(name: String, urls: [URL]) async throws -> DesktopIconPack {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let imported = try await Task.detached(priority: .userInitiated) {
            try IconImport.read(urls, titles: [:])
        }.value
        guard !imported.isEmpty else {
            throw IconThemeError.invalidInput("没有读取到 PNG 图标，请检查文件名是否为 Bundle ID（如 com.apple.Maps.png）")
        }
        let icons = imported.map {
            DesktopIconItem(id: $0.id, title: $0.title, pngData: $0.png)
        }
        let pack = DesktopIconPack(
            id: UUID(),
            name: trimmed.isEmpty ? "图标包 \(packs.count + 1)" : trimmed,
            icons: icons,
            createdAt: Date()
        )
        packs.insert(pack, at: 0)
        persist()
        return pack
    }

    func addMockPack() {
        // Small generated preview pack for simulator / UI walkthrough. Uses a
        // simple solid-color PNG so no asset is required.
        let demo = [
            DesktopIconItem(id: "com.apple.Maps", title: "地图", pngData: Self.demoPNG(color: .systemBlue)),
            DesktopIconItem(id: "com.apple.mobilesafari", title: "Safari", pngData: Self.demoPNG(color: .systemCyan)),
            DesktopIconItem(id: "com.apple.Photos", title: "照片", pngData: Self.demoPNG(color: .systemPink)),
        ]
        let pack = DesktopIconPack(id: UUID(), name: "示例图标包", icons: demo, createdAt: Date())
        packs.insert(pack, at: 0)
        persist()
    }

    /// 从「图标仓库」解锁 / 下载后保存到本机图标包列表；同远端 ID 的旧包会被更新替换。
    @discardableResult
    func saveRemotePack(name: String, icons: [DesktopIconItem], remoteID: String) -> DesktopIconPack {
        let pack = DesktopIconPack(
            id: UUID(),
            name: name,
            icons: icons,
            createdAt: Date(),
            remoteID: remoteID
        )
        packs.removeAll { $0.remoteID == remoteID }
        packs.insert(pack, at: 0)
        persist()
        return pack
    }

    func delete(_ pack: DesktopIconPack) {
        packs.removeAll { $0.id == pack.id }
        persist()
    }

    private static func demoPNG(color: UIColor) -> Data {
        let size = CGSize(width: 128, height: 128)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.white.withAlphaComponent(0.9).setFill()
            ctx.fill(CGRect(x: 34, y: 34, width: 60, height: 60))
        }
        return image.pngData() ?? Data()
    }
}
