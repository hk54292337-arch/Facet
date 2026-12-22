// SPDX-License-Identifier: GPL-3.0-only
//
//  StoreManager.swift
//  CoolDesktop
//
//  Paid icon repository client. The repository URL and card-shop URL are
//  reserved config slots (Info.plist keys CoolDesktopIconRepoURL /
//  CoolDesktopShopURL, editable in the 仓库 tab).
//
//  Server contract (see server/activation_server.py):
//    GET  {repo}/api/store/packs
//    POST {repo}/api/store/unlock    {"code","pack_id","udid"}
//    GET  {repo}/api/store/packs/{id}/manifest[?code=&udid=]
//

import Foundation
import SwiftUI

struct StorePack: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var summary: String?
    var author: String?
    var price: Double?
    var priceText: String?
    var requiresPurchase: Bool?
    var iconCount: Int?
    var coverUrl: String?

    var isPaid: Bool {
        if let flag = requiresPurchase { return flag }
        return (price ?? 0) > 0
    }

    var displayPrice: String {
        if let text = priceText, !text.isEmpty { return text }
        let value = price ?? 0
        return value > 0 ? String(format: "¥%.2f", value) : "免费"
    }
}

struct StoreCatalogResponse: Codable {
    let ok: Bool?
    let packs: [StorePack]?
    let message: String?
}

struct StoreUnlockRequest: Codable {
    let code: String
    let packId: String
    let udid: String
}

struct StoreUnlockResponse: Codable {
    let ok: Bool
    let message: String?
    let packId: String?
    let code: String?
    let downloadUrl: String?
}

struct StoreManifestIcon: Codable {
    let bundleId: String
    let title: String?
    let pngBase64: String
}

struct StoreManifestResponse: Codable {
    let ok: Bool
    let message: String?
    let pack: StorePack?
    let icons: [StoreManifestIcon]?
}

@MainActor
final class StoreManager: ObservableObject {
    @Published var packs: [StorePack] = []
    @Published var loading = false
    @Published var errorText: String?
    @Published var noticeMessage: String?
    @Published var repoBaseURL: String
    @Published var shopURL: String
    @Published var busyPackID: String?
    /// packID -> 解锁时使用的卡密（免费包为空串）；按仓库地址隔离存储。
    @Published var unlockCodes: [String: String] = [:]

    private let defaults = UserDefaults.standard
    private let repoKey = "cool.store.repo"
    private let shopKey = "cool.store.shop"
    private let unlockedKey = "cool.store.unlocked"

    init() {
        let infoRepo = (Bundle.main.object(forInfoDictionaryKey: "CoolDesktopIconRepoURL") as? String) ?? ""
        let infoShop = (Bundle.main.object(forInfoDictionaryKey: "CoolDesktopShopURL") as? String) ?? ""
        if let savedRepo = defaults.string(forKey: repoKey) {
            repoBaseURL = savedRepo
        } else {
            repoBaseURL = infoRepo
        }
        if let savedShop = defaults.string(forKey: shopKey) {
            shopURL = savedShop
        } else {
            shopURL = infoShop
        }
        if let data = defaults.data(forKey: unlockedKey),
           let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            unlockCodes = saved
        }
    }

    var trimmedBase: String {
        var base = repoBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    var isConfigured: Bool { !trimmedBase.isEmpty }

    var trimmedShop: String {
        shopURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var adminPageURL: URL? {
        guard isConfigured else { return nil }
        return URL(string: trimmedBase + "/admin")
    }

    var shopPageURL: URL? {
        guard !trimmedShop.isEmpty else { return nil }
        return URL(string: trimmedShop)
    }

    func saveSettings() {
        repoBaseURL = trimmedBase
        shopURL = trimmedShop
        defaults.set(repoBaseURL, forKey: repoKey)
        defaults.set(shopURL, forKey: shopKey)
    }

    // MARK: - Unlock state

    private func storageKey(for packID: String) -> String {
        "\(trimmedBase)|\(packID)"
    }

    func isUnlocked(_ pack: StorePack) -> Bool {
        if !pack.isPaid { return true }
        return unlockCodes[storageKey(for: pack.id)] != nil
    }

    private func savedCode(for pack: StorePack) -> String {
        unlockCodes[storageKey(for: pack.id)] ?? ""
    }

    private func markUnlocked(pack: StorePack, code: String) {
        unlockCodes[storageKey(for: pack.id)] = code
        if let data = try? JSONEncoder().encode(unlockCodes) {
            defaults.set(data, forKey: unlockedKey)
        }
    }

    // MARK: - Catalog

    func loadCatalog() async {
        guard isConfigured else {
            packs = []
            errorText = nil
            return
        }
        guard !loading else { return }
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            guard let url = URL(string: trimmedBase + "/api/store/packs") else {
                throw URLError(.badURL)
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let decoded = try JSONDecoder().decode(StoreCatalogResponse.self, from: data)
            if decoded.ok == false {
                errorText = decoded.message ?? "图标仓库返回失败"
                packs = []
            } else {
                packs = decoded.packs ?? []
            }
        } catch {
            packs = []
            errorText = "加载图标仓库失败：\(error.localizedDescription)"
        }
    }

    func coverURL(for pack: StorePack) -> URL? {
        guard let raw = pack.coverUrl, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        return URL(string: trimmedBase + (raw.hasPrefix("/") ? raw : "/" + raw))
    }

    // MARK: - Unlock & import

    private func manifestURL(packID: String) -> URL? {
        URL(string: trimmedBase + "/api/store/packs/\(packID)/manifest")
    }

    /// 解锁（付费包需要购买后获得的卡密），成功后下载图标包并保存到「我的图标包」。
    /// 返回 nil 表示成功；否则返回给用户看的失败原因。
    func unlockAndImport(pack: StorePack, code rawCode: String, udid: String, packStore: IconPackStore) async -> String? {
        guard isConfigured else { return "尚未配置图标仓库地址" }
        guard busyPackID == nil else { return "正在处理中，请稍候" }
        busyPackID = pack.id
        defer { busyPackID = nil }

        let clean = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var codeToUse = clean

        if pack.isPaid {
            guard !clean.isEmpty else { return "请输入购买后获得的图标包卡密" }
            guard let url = URL(string: trimmedBase + "/api/store/unlock") else { return "图标仓库地址格式不正确" }
            do {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 15
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(StoreUnlockRequest(code: clean, packId: pack.id, udid: udid))
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                let decoded = try JSONDecoder().decode(StoreUnlockResponse.self, from: data)
                guard decoded.ok else {
                    return decoded.message?.isEmpty == false ? decoded.message! : "解锁失败，请检查卡密"
                }
                markUnlocked(pack: pack, code: clean)
            } catch {
                return "解锁请求失败：\(error.localizedDescription)"
            }
        } else {
            codeToUse = ""
            markUnlocked(pack: pack, code: "")
        }

        return await downloadManifestAndImport(pack: pack, code: codeToUse, udid: udid, packStore: packStore)
    }

    /// 已解锁的图标包：重新下载 / 导入到「我的图标包」。
    func reimport(pack: StorePack, udid: String, packStore: IconPackStore) async -> String? {
        guard isConfigured else { return "尚未配置图标仓库地址" }
        guard isUnlocked(pack) else { return "该图标包尚未解锁" }
        guard busyPackID == nil else { return "正在处理中，请稍候" }
        busyPackID = pack.id
        defer { busyPackID = nil }
        return await downloadManifestAndImport(pack: pack, code: savedCode(for: pack), udid: udid, packStore: packStore)
    }

    private func downloadManifestAndImport(pack: StorePack, code: String, udid: String, packStore: IconPackStore) async -> String? {
        guard var components = manifestURL(packID: pack.id).flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            return "下载地址格式不正确"
        }
        if pack.isPaid {
            components.queryItems = [
                URLQueryItem(name: "code", value: code),
                URLQueryItem(name: "udid", value: udid),
            ]
        }
        guard let url = components.url else { return "下载地址格式不正确" }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                if let decoded = try? JSONDecoder().decode(StoreManifestResponse.self, from: data),
                   let message = decoded.message, !message.isEmpty {
                    return "下载图标包失败：\(message)"
                }
                return "下载图标包失败（服务器返回错误）"
            }
            let manifest = try JSONDecoder().decode(StoreManifestResponse.self, from: data)
            guard manifest.ok, let rawIcons = manifest.icons, !rawIcons.isEmpty else {
                return manifest.message?.isEmpty == false ? manifest.message! : "图标包里没有可用图标"
            }
            var items: [DesktopIconItem] = []
            for icon in rawIcons {
                guard let png = Data(base64Encoded: icon.pngBase64), !png.isEmpty else { continue }
                items.append(DesktopIconItem(id: icon.bundleId, title: icon.title ?? icon.bundleId, pngData: png))
            }
            guard !items.isEmpty else { return "图标包数据无法解析" }
            let name = manifest.pack?.name ?? pack.name
            packStore.saveRemotePack(name: name, icons: items, remoteID: pack.id)
            noticeMessage = "已解锁并导入「\(name)」，共 \(items.count) 个图标。到「图标包」页即可应用到桌面。"
            return nil
        } catch {
            return "下载图标包失败：\(error.localizedDescription)"
        }
    }
}
