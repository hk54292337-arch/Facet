// SPDX-License-Identifier: GPL-3.0-only
//
//  PersonalizeTools.swift
//  Lock Screen wallpapers (.tendies), Phone keypad themes (.passthm) and the
//  Lock Screen footnote text. The wallpaper flow follows Kianuni/Erosion-CN's
//  PosterBoard page (GPL-3.0): import and apply only.
//

import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - Shared helpers

enum PersonalizeError: LocalizedError {
    case noAccess
    case notReady
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .noAccess: return "无法访问系统目录。" + FeatureGate.signingHint
        case .notReady: return "还没有连接到系统目录，请先点「重试」。"
        case .invalid(let reason): return reason
        }
    }
}

private func documentsDirectory(_ name: String) -> URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(name, isDirectory: true)
}

private func listDirectory(_ url: URL) -> [URL] {
    (try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
}

private func isDirectory(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
}

private struct WorkingOverlay: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if active {
                ProgressView("处理中…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

private extension View {
    func working(_ active: Bool) -> some View { modifier(WorkingOverlay(active: active)) }
}

private struct ConnectionRow: View {
    let locating: Bool
    let ready: Bool
    let detail: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(ready ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(locating ? "正在连接系统目录…" : (ready ? "系统目录已就绪" : "未能连接系统目录"))
                    .font(.subheadline.weight(.medium))
                Text(ready ? detail : FeatureGate.signingHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if locating {
                ProgressView()
            } else if !ready {
                Button("重试", action: retry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private var symbol: String {
        if locating { return "arrow.triangle.2.circlepath" }
        return ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
    }
}

// MARK: - Lock Screen wallpaper

enum PBTarget: String, Codable {
    case wpKit, mercury, photos

    var extensionID: String {
        switch self {
        case .wpKit: return "com.apple.WallpaperKit.CollectionsPoster"
        case .mercury: return "com.apple.MercuryPoster"
        case .photos: return "com.apple.PhotosUIPrivate.PhotosPosterProvider"
        }
    }

    var title: String {
        switch self {
        case .wpKit: return "壁纸合集"
        case .mercury: return "水星壁纸"
        case .photos: return "照片壁纸"
        }
    }
}

struct WallpaperPackage: Codable, Identifiable {
    var id: String
    var name: String
    var folder: String
    var target: PBTarget
    var descriptors: [String]
    var enabled: Bool
}

enum PosterBoardEngine {
    static let containerID = "com.apple.PosterBoard"
    private static let storeName = "PRBPosterExtensionDataStore"

    /// `<container>/Library/Application Support/PRBPosterExtensionDataStore/<version>/Extensions/<id>/descriptors`
    static func descriptorsDir(container: String, target: PBTarget) -> String {
        let root = container + "/Library/Application Support/" + storeName
        var version = "61"
        if let children = try? FileManager.default.contentsOfDirectory(atPath: root),
           let highest = children.compactMap({ Int($0) }).max() {
            version = String(highest)
        }
        return root + "/" + version + "/Extensions/" + target.extensionID + "/descriptors"
    }

    /// Finds the descriptor folders in an extracted .tendies tree. Packages are
    /// packaged inconsistently, so this accepts the three common layouts.
    static func findDescriptors(in root: URL) -> (target: PBTarget, folders: [URL])? {
        var level = root
        for _ in 0..<3 {
            let children = listDirectory(level)
            if let dir = children.first(where: { isDirectory($0) && $0.lastPathComponent.lowercased().contains("descriptor") }) {
                let items = listDirectory(dir)
                let folders = items.filter(isDirectory)
                if !folders.isEmpty {
                    var target = PBTarget.wpKit
                    if dir.lastPathComponent.lowercased().contains("video")
                        || items.contains(where: { $0.lastPathComponent == "VideoCAML" }) {
                        target = .photos
                    }
                    return (target, folders)
                }
            }
            if let holder = children.first(where: { isDirectory($0) && $0.lastPathComponent.lowercased().contains("container") }) {
                for target in [PBTarget.wpKit, .mercury, .photos] {
                    let dir = URL(fileURLWithPath: descriptorsDir(container: holder.path, target: target))
                    let folders = listDirectory(dir).filter(isDirectory)
                    if !folders.isEmpty { return (target, folders) }
                }
            }
            guard children.count == 1, isDirectory(children[0]) else { break }
            level = children[0]
        }
        return nil
    }

    /// Unpacks a .tendies file into the app's own storage.
    static func importPackage(from fileURL: URL, into store: URL) throws -> WallpaperPackage {
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("tendies-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }

        try MiniZip.extract(fileURL: fileURL, to: temporary)
        guard let found = findDescriptors(in: temporary) else {
            throw PersonalizeError.invalid("这个 .tendies 包里没有找到壁纸数据，请换一个壁纸包。")
        }

        let folder = "wp-\(UUID().uuidString)"
        let destination = store.appendingPathComponent(folder)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var names: [String] = []
        for source in found.folders {
            // Mercury looks its descriptors up by name; the others go by UUID.
            let name = found.target == .mercury ? source.lastPathComponent : UUID().uuidString
            let target = destination.appendingPathComponent(name)
            try fm.copyItem(at: source, to: target)
            if found.target != .mercury { randomizeIDs(in: target) }
            names.append(name)
        }
        return WallpaperPackage(
            id: UUID().uuidString,
            name: fileURL.deletingPathExtension().lastPathComponent,
            folder: folder,
            target: found.target,
            descriptors: names,
            enabled: true)
    }

    /// Gives every copied descriptor a fresh identifier so it does not clash
    /// with a wallpaper that is already on the device.
    private static func randomizeIDs(in descriptor: URL) {
        let fm = FileManager.default
        let identifier = String(Int.random(in: 9999...99999))
        guard let files = fm.enumerator(at: descriptor, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        for case let file as URL in files {
            switch file.lastPathComponent {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try? Data(identifier.utf8).write(to: file, options: .atomic)
            case "com.apple.posterkit.provider.contents.userInfo":
                setPlistValue(identifier, forKey: "wallpaperRepresentingIdentifier", in: file)
            case "Wallpaper.plist":
                setPlistValue(identifier, forKey: "identifier", in: file)
            default:
                continue
            }
        }
    }

    private static func setPlistValue(_ value: String, forKey key: String, in file: URL) {
        guard let data = FileManager.default.contents(atPath: file.path),
              var dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else { return }
        dict[key] = value
        guard let updated = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) else { return }
        try? updated.write(to: file, options: .atomic)
    }

    /// Copies the selected packages into PosterBoard's store.
    static func apply(_ packages: [WallpaperPackage], container: String, store: URL) throws -> Int {
        let fm = FileManager.default
        guard CrossContainer.grant(container) else { throw PersonalizeError.noAccess }
        var copied = 0
        for package in packages {
            let directory = descriptorsDir(container: container, target: package.target)
            try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
            guard CrossContainer.grant(directory) else { throw PersonalizeError.noAccess }
            for name in package.descriptors {
                let source = store.appendingPathComponent(package.folder).appendingPathComponent(name)
                let targetName = package.target == .mercury ? name : UUID().uuidString
                try fm.copyItem(at: source, to: URL(fileURLWithPath: directory).appendingPathComponent(targetName))
                copied += 1
            }
        }
        return copied
    }

    /// Removes every wallpaper stored under the given targets. PosterBoard
    /// rebuilds its own built-in entries on the next launch.
    static func reset(_ targets: [PBTarget], container: String) throws {
        let fm = FileManager.default
        guard CrossContainer.grant(container) else { throw PersonalizeError.noAccess }
        for target in targets {
            let directory = descriptorsDir(container: container, target: target)
            guard fm.fileExists(atPath: directory) else { continue }
            guard CrossContainer.grant(directory) else { throw PersonalizeError.noAccess }
            for child in (try? fm.contentsOfDirectory(atPath: directory)) ?? [] {
                try? fm.removeItem(atPath: directory + "/" + child)
            }
        }
    }
}

@MainActor
final class LockWallpaperModel: ObservableObject {
    @Published private(set) var packages: [WallpaperPackage] = []
    @Published private(set) var containerPath = ""
    @Published private(set) var locating = false
    @Published private(set) var busy = false
    @Published var message: String?

    private let store = documentsDirectory("PosterBoard")
    private let index = documentsDirectory("PosterBoard").appendingPathComponent("packages.json")
    private var lookedUp = false

    var selectedCount: Int { packages.filter(\.enabled).reduce(0) { $0 + $1.descriptors.count } }

    init() {
        let fm = FileManager.default
        try? fm.createDirectory(at: store, withIntermediateDirectories: true)
        if let data = fm.contents(atPath: index.path),
           let saved = try? JSONDecoder().decode([WallpaperPackage].self, from: data) {
            packages = saved
        }
    }

    func locate(force: Bool = false) {
        if !force, lookedUp || locating { return }
        guard !locating else { return }
        locating = true
        Task.detached(priority: .userInitiated) {
            let path = CrossContainer.locate(identifier: PosterBoardEngine.containerID) ?? ""
            await MainActor.run {
                self.locating = false
                self.lookedUp = true
                self.containerPath = path
            }
        }
    }

    func importPackage(_ url: URL) {
        guard !busy else { return }
        busy = true
        let store = self.store
        Task.detached(priority: .userInitiated) {
            let result = Result { try PosterBoardEngine.importPackage(from: url, into: store) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success(let package):
                    self.packages.append(package)
                    self.save()
                    self.message = "已导入「\(package.name)」，点「应用到锁屏」写入。"
                case .failure(let error):
                    self.message = "导入失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func setEnabled(_ enabled: Bool, for package: WallpaperPackage) {
        guard let index = packages.firstIndex(where: { $0.id == package.id }) else { return }
        packages[index].enabled = enabled
        save()
    }

    func remove(_ package: WallpaperPackage) {
        try? FileManager.default.removeItem(at: store.appendingPathComponent(package.folder))
        packages.removeAll { $0.id == package.id }
        save()
    }

    func apply() {
        guard !busy else { return }
        guard !containerPath.isEmpty else {
            message = PersonalizeError.notReady.localizedDescription
            locate(force: true)
            return
        }
        let selected = packages.filter(\.enabled)
        guard !selected.isEmpty else {
            message = "请先导入壁纸包。"
            return
        }
        busy = true
        let container = containerPath
        let store = self.store
        Task.detached(priority: .userInitiated) {
            let result = Result { try PosterBoardEngine.apply(selected, container: container, store: store) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success(let count):
                    FacetLog.shared.append("[wallpaper] applied \(count) descriptors")
                    self.message = "已写入 \(count) 个壁纸。重启手机后，长按锁屏 → 自定 → 选择壁纸即可看到。如果没有出现，点「重置壁纸合集」后再重新应用。"
                case .failure(let error):
                    self.message = "应用失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func reset() {
        guard !busy else { return }
        guard !containerPath.isEmpty else {
            message = PersonalizeError.notReady.localizedDescription
            locate(force: true)
            return
        }
        busy = true
        let container = containerPath
        Task.detached(priority: .userInitiated) {
            let result = Result { try PosterBoardEngine.reset([.wpKit, .mercury], container: container) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success:
                    self.message = "已清除壁纸合集和水星壁纸。重启手机后生效。"
                case .failure(let error):
                    self.message = "重置失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(packages) {
            try? data.write(to: index, options: .atomic)
        }
    }
}

struct LockWallpaperTool: View {
    @StateObject private var model = LockWallpaperModel()
    @State private var showImporter = false

    var body: some View {
        List {
            Section {
                ConnectionRow(locating: model.locating, ready: !model.containerPath.isEmpty,
                              detail: "壁纸包由你自行获取，这里只负责导入和应用") {
                    model.locate(force: true)
                }
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("导入 .tendies 壁纸包", systemImage: "square.and.arrow.down")
                }
                ForEach(model.packages) { package in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(package.name).lineLimit(1)
                            Text("\(package.target.title) · \(package.descriptors.count) 个壁纸")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { model.packages.first(where: { $0.id == package.id })?.enabled ?? false },
                            set: { model.setEnabled($0, for: package) }
                        ))
                        .labelsHidden()
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) { model.remove(package) }
                    }
                }
            } header: {
                Text("已导入")
            } footer: {
                Text("壁纸包需要你自己在网上找 .tendies 文件，保存到「文件」App 后在这里导入。")
            }

            Section {
                Button {
                    model.apply()
                } label: {
                    Label("应用到锁屏", systemImage: "lock.fill")
                }
                .disabled(model.busy || model.containerPath.isEmpty || model.selectedCount == 0)

                Button(role: .destructive) {
                    model.reset()
                } label: {
                    Label("重置壁纸合集", systemImage: "arrow.uturn.backward")
                }
                .disabled(model.busy || model.containerPath.isEmpty)
            } footer: {
                Text("应用后需要重启手机才会生效。「重置壁纸合集」会清掉锁屏壁纸选择器里的第三方壁纸，恢复系统默认。")
            }
        }
        .navigationTitle("自定义锁屏壁纸")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.locate() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { model.importPackage(url) }
        }
        .disabled(model.busy)
        .working(model.busy)
        .alert("自定义锁屏壁纸", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("好", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }
}

// MARK: - Phone keypad theme

enum KeypadKey: String, CaseIterable {
    case one, two, three, four, five, six, seven, eight, nine, star, zero, pound

    var token: String {
        switch self {
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .six: return "6"
        case .seven: return "7"
        case .eight: return "8"
        case .nine: return "9"
        case .star: return "*"
        case .zero: return "0"
        case .pound: return "#"
        }
    }

    /// The letters printed under the digit; `+` for zero, nothing for 1, * and #.
    private var letters: String {
        switch self {
        case .two: return "A B C"
        case .three: return "D E F"
        case .four: return "G H I"
        case .five: return "J K L"
        case .six: return "M N O"
        case .seven: return "P Q R S"
        case .eight: return "T U V"
        case .nine: return "W X Y Z"
        case .zero: return "+"
        default: return ""
        }
    }
}

struct KeypadTheme: Codable, Identifiable {
    var id: String
    var name: String
    var folder: String
    var count: Int
}

enum KeypadEngine {
    static let containerID = "com.apple.mobilephone"
    static let relativeDirectory = "Library/Caches/TelephonyUI-10"
    /// Light, dark, highlight and bold variants of every key.
    static let suffixes = ["--mask.png", "--white.png", "-hi-mask.png", "-hi-white.png", "--white-bold.png", "--mask-bold.png"]

    static func fileName(prefix: String, key: KeypadKey, suffix: String) -> String {
        prefix + "-" + key.token + "-" + key.letters + suffix
    }

    /// Splits `other-2-A B C--white.png` into its locale prefix, key and appearance.
    static func parse(_ fileName: String) -> (prefix: String, key: KeypadKey, appearance: String)? {
        guard fileName.lowercased().hasSuffix(".png") else { return nil }
        let stem = String(fileName.dropLast(4))
        let parts = stem.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 4, let key = KeypadKey.allCases.first(where: { $0.token == parts[1] }) else { return nil }
        guard let appearance = parts.reversed().first(where: { $0 == "mask" || $0 == "white" }) else { return nil }
        return (parts[0], key, appearance)
    }

    private static func isPNG(_ data: Data) -> Bool {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        return data.count > 64 && Array(data.prefix(8)) == signature && UIImage(data: data) != nil
    }

    /// Unpacks a .passthm theme and stores one image per key.
    static func importTheme(from fileURL: URL, into store: URL, dark: Bool) throws -> KeypadTheme {
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("passthm-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }

        try MiniZip.extract(fileURL: fileURL, to: temporary)

        // The images sit at the top level, inside one wrapper folder, or inside
        // a TelephonyUI-N folder.
        var level = temporary
        for _ in 0..<3 {
            let children = listDirectory(level)
            if let named = children.first(where: { ["TelephonyUI-8", "TelephonyUI-9", "TelephonyUI-10"].contains($0.lastPathComponent) }) {
                level = named
                break
            }
            if children.contains(where: { $0.pathExtension.lowercased() == "png" }) { break }
            guard children.count == 1, isDirectory(children[0]) else { break }
            level = children[0]
        }

        let files = listDirectory(level).filter {
            $0.pathExtension.lowercased() == "png" && !$0.lastPathComponent.contains("-hi-")
        }
        let preferred = dark ? "white" : "mask"
        var images: [KeypadKey: Data] = [:]
        for appearance in [preferred, preferred == "white" ? "mask" : "white"] {
            for file in files where images.count < KeypadKey.allCases.count {
                guard let parsed = parse(file.lastPathComponent), parsed.appearance == appearance,
                      images[parsed.key] == nil,
                      let data = try? Data(contentsOf: file), isPNG(data) else { continue }
                images[parsed.key] = data
            }
        }
        guard !images.isEmpty else {
            throw PersonalizeError.invalid("这个主题包里没有找到拨号键盘图片。")
        }

        let folder = "kp-\(UUID().uuidString)"
        let destination = store.appendingPathComponent(folder)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for (key, data) in images {
            try data.write(to: destination.appendingPathComponent(key.rawValue + ".png"), options: .atomic)
        }
        return KeypadTheme(id: UUID().uuidString, name: fileURL.deletingPathExtension().lastPathComponent, folder: folder, count: images.count)
    }

    static func images(for theme: KeypadTheme, in store: URL) -> [KeypadKey: Data] {
        var images: [KeypadKey: Data] = [:]
        let folder = store.appendingPathComponent(theme.folder)
        for key in KeypadKey.allCases {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(key.rawValue + ".png")) {
                images[key] = data
            }
        }
        return images
    }

    /// Writes the theme into the Phone app's keypad cache. Existing files are
    /// backed up first so they can be put back later. Returns the file names written.
    static func apply(_ images: [KeypadKey: Data], container: String, backup: URL) throws -> [String] {
        let fm = FileManager.default
        let directory = container + "/" + relativeDirectory
        guard CrossContainer.grant(container) else { throw PersonalizeError.noAccess }
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
        guard CrossContainer.grant(directory) else { throw PersonalizeError.noAccess }

        // Every locale the system may ask for, with the ones already cached first.
        var prefixes: [String] = []
        for file in (try? fm.contentsOfDirectory(atPath: directory)) ?? [] {
            if let parsed = parse(file), !prefixes.contains(parsed.prefix) { prefixes.append(parsed.prefix) }
        }
        for prefix in ["other", "en", "zh-Hans", "zh"] where !prefixes.contains(prefix) {
            prefixes.append(prefix)
        }

        try fm.createDirectory(at: backup, withIntermediateDirectories: true)
        var written: [String] = []
        for prefix in prefixes {
            for key in KeypadKey.allCases {
                guard let data = images[key] else { continue }
                for suffix in suffixes {
                    let name = fileName(prefix: prefix, key: key, suffix: suffix)
                    let target = directory + "/" + name
                    let saved = backup.appendingPathComponent(name)
                    if !fm.fileExists(atPath: saved.path), let current = fm.contents(atPath: target) {
                        try current.write(to: saved, options: .atomic)
                    }
                    try CrossContainer.write(data, to: target)
                    written.append(name)
                }
            }
        }
        return written
    }

    /// Puts the original keypad images back and removes the rest.
    static func restore(written: [String], container: String, backup: URL) throws {
        let directory = container + "/" + relativeDirectory
        guard CrossContainer.grant(container) else { throw PersonalizeError.noAccess }
        guard FileManager.default.fileExists(atPath: directory) else { return }
        guard CrossContainer.grant(directory) else { throw PersonalizeError.noAccess }
        for name in written {
            let target = directory + "/" + name
            let saved = backup.appendingPathComponent(name)
            if let data = FileManager.default.contents(atPath: saved.path) {
                try CrossContainer.write(data, to: target)
            } else if FileManager.default.fileExists(atPath: target) {
                try FileManager.default.removeItem(atPath: target)
            }
        }
    }
}

@MainActor
final class KeypadThemeModel: ObservableObject {
    @Published private(set) var themes: [KeypadTheme] = []
    @Published private(set) var selectedID: String?
    @Published private(set) var containerPath = ""
    @Published private(set) var locating = false
    @Published private(set) var busy = false
    @Published private(set) var isApplied = false
    @Published var message: String?

    private let store = documentsDirectory("KeypadThemes")
    private let backup = documentsDirectory("KeypadBackup")
    private let index = documentsDirectory("KeypadThemes").appendingPathComponent("themes.json")
    private let writtenKey = "KeypadTheme.written"
    private let selectedKey = "KeypadTheme.selected"
    private var lookedUp = false

    init() {
        let defaults = UserDefaults.standard
        try? FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        if let data = FileManager.default.contents(atPath: index.path),
           let saved = try? JSONDecoder().decode([KeypadTheme].self, from: data) {
            themes = saved
        }
        selectedID = defaults.string(forKey: selectedKey)
        isApplied = !(defaults.stringArray(forKey: writtenKey) ?? []).isEmpty
    }

    func locate(force: Bool = false) {
        if !force, lookedUp || locating { return }
        locating = true
        Task.detached(priority: .userInitiated) {
            let path = CrossContainer.locate(identifier: KeypadEngine.containerID) ?? ""
            await MainActor.run {
                self.locating = false
                self.lookedUp = true
                self.containerPath = path
            }
        }
    }

    func importTheme(_ url: URL) {
        guard !busy else { return }
        busy = true
        let dark = UIScreen.main.traitCollection.userInterfaceStyle == .dark
        let store = self.store
        Task.detached(priority: .userInitiated) {
            let result = Result { try KeypadEngine.importTheme(from: url, into: store, dark: dark) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success(let theme):
                    self.themes.insert(theme, at: 0)
                    self.selectedID = theme.id
                    UserDefaults.standard.set(theme.id, forKey: self.selectedKey)
                    self.save()
                    self.message = "已导入「\(theme.name)」（\(theme.count) 个按键），点「应用」后重启手机生效。"
                case .failure(let error):
                    self.message = "导入失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func select(_ theme: KeypadTheme) {
        selectedID = theme.id
        UserDefaults.standard.set(theme.id, forKey: selectedKey)
    }

    func remove(_ theme: KeypadTheme) {
        try? FileManager.default.removeItem(at: store.appendingPathComponent(theme.folder))
        themes.removeAll { $0.id == theme.id }
        if selectedID == theme.id { selectedID = themes.first?.id }
        save()
    }

    func apply() {
        guard !busy else { return }
        guard let theme = themes.first(where: { $0.id == selectedID }) else {
            message = "请先导入拨号主题包。"
            return
        }
        guard !containerPath.isEmpty else {
            message = PersonalizeError.notReady.localizedDescription
            locate(force: true)
            return
        }
        busy = true
        let images = KeypadEngine.images(for: theme, in: store)
        let container = containerPath
        let backup = self.backup
        Task.detached(priority: .userInitiated) {
            let result = Result { try KeypadEngine.apply(images, container: container, backup: backup) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success(let written):
                    UserDefaults.standard.set(written, forKey: self.writtenKey)
                    self.isApplied = true
                    self.message = "拨号键盘已写入。重启手机后生效（也可以打开「电话」App 切换一次深色/浅色模式）。"
                case .failure(let error):
                    self.message = "应用失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func restore() {
        guard !busy else { return }
        let written = UserDefaults.standard.stringArray(forKey: writtenKey) ?? []
        guard !written.isEmpty else {
            message = "当前没有应用过拨号主题。"
            return
        }
        guard !containerPath.isEmpty else {
            message = PersonalizeError.notReady.localizedDescription
            locate(force: true)
            return
        }
        busy = true
        let container = containerPath
        let backup = self.backup
        Task.detached(priority: .userInitiated) {
            let result = Result { try KeypadEngine.restore(written: written, container: container, backup: backup) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success:
                    UserDefaults.standard.removeObject(forKey: self.writtenKey)
                    self.isApplied = false
                    self.message = "已恢复系统默认拨号键盘。重启手机后生效。"
                case .failure(let error):
                    self.message = "恢复失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(themes) {
            try? data.write(to: index, options: .atomic)
        }
    }
}

struct KeypadThemeTool: View {
    @StateObject private var model = KeypadThemeModel()
    @State private var showImporter = false

    var body: some View {
        List {
            Section {
                ConnectionRow(locating: model.locating, ready: !model.containerPath.isEmpty,
                              detail: model.isApplied ? "当前已应用拨号主题" : "当前是系统默认键盘") {
                    model.locate(force: true)
                }
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("导入拨号主题包", systemImage: "square.and.arrow.down")
                }
                ForEach(model.themes) { theme in
                    Button {
                        model.select(theme)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.name).foregroundStyle(.primary).lineLimit(1)
                                Text("\(theme.count) 个按键")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.selectedID == theme.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) { model.remove(theme) }
                    }
                }
            } header: {
                Text("已导入")
            } footer: {
                Text("支持 .passthm 主题包，可在网上自行查找，保存到「文件」App 后在这里导入。")
            }

            Section {
                Button {
                    model.apply()
                } label: {
                    Label("应用拨号键盘", systemImage: "circle.grid.3x3.fill")
                }
                .disabled(model.busy || model.containerPath.isEmpty || model.selectedID == nil)

                Button(role: .destructive) {
                    model.restore()
                } label: {
                    Label("恢复系统默认键盘", systemImage: "arrow.uturn.backward")
                }
                .disabled(model.busy || !model.isApplied)
            } footer: {
                Text("应用前会自动备份系统原图，随时可以恢复。")
            }
        }
        .navigationTitle("拨号键盘美化")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.locate() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { model.importTheme(url) }
        }
        .disabled(model.busy)
        .working(model.busy)
        .alert("拨号键盘美化", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("好", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }
}

// MARK: - Lock Screen footnote

@MainActor
final class LockFootnoteModel: ObservableObject {
    @Published var text = ""
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published var message: String?

    private var filePath = ""
    private var lookedUp = false

    func load(force: Bool = false) {
        if !force, lookedUp || busy { return }
        busy = true
        Task.detached(priority: .userInitiated) {
            let result: (path: String, current: String?) = {
                guard let container = CrossContainer.locate(identifier: "systemgroup.com.apple.configurationprofiles") else {
                    return ("", nil)
                }
                let directory = container + "/Library/ConfigurationProfiles"
                guard CrossContainer.grant(directory) else { return ("", nil) }
                let file = directory + "/SharedDeviceConfiguration.plist"
                if let data = FileManager.default.contents(atPath: file),
                   let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
                    return (file, dict["LockScreenFootnote"] as? String ?? "")
                }
                return (file, "")
            }()
            await MainActor.run {
                self.busy = false
                self.lookedUp = true
                self.filePath = result.path
                self.ready = !result.path.isEmpty
                if let current = result.current { self.text = current }
            }
        }
    }

    func apply() {
        guard !busy else { return }
        guard ready else {
            message = PersonalizeError.notReady.localizedDescription
            load(force: true)
            return
        }
        busy = true
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let file = filePath
        Task.detached(priority: .userInitiated) {
            let result = Result { () throws -> Bool in
                let fm = FileManager.default
                var dict: [String: Any] = [:]
                if let data = fm.contents(atPath: file),
                   let parsed = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
                    dict = parsed
                }
                if value.isEmpty {
                    dict.removeValue(forKey: "LockScreenFootnote")
                } else {
                    dict["LockScreenFootnote"] = value
                }
                // Drop the file entirely when it carries nothing.
                if dict.isEmpty {
                    if fm.fileExists(atPath: file) { try fm.removeItem(atPath: file) }
                    return true
                }
                let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
                try CrossContainer.write(data, to: file)
                return true
            }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success:
                    FacetLog.shared.append("[footnote] \(value.isEmpty ? "cleared" : "updated")")
                    self.message = value.isEmpty ? "已清除锁屏底部文字。" : "已写入锁屏底部文字。"
                case .failure(let error):
                    self.message = "写入失败：\(error.localizedDescription)"
                }
            }
        }
    }
}

struct LockFootnoteTool: View {
    @StateObject private var model = LockFootnoteModel()
    @EnvironmentObject private var app: AppModel
    @FocusState private var focused: Bool

    var body: some View {
        List {
            Section {
                ConnectionRow(locating: model.busy, ready: model.ready,
                              detail: "已连接，可以写入文字") {
                    model.load(force: true)
                }
                TextField("输入要显示的文字", text: $model.text, axis: .vertical)
                    .lineLimit(1...2)
                    .focused($focused)
                    .disabled(model.busy || !model.ready)
                Button {
                    focused = false
                    model.apply()
                } label: {
                    Label("写入锁屏", systemImage: "lock.fill")
                }
                .disabled(model.busy || !model.ready)
                Button(role: .destructive) {
                    model.text = ""
                    model.apply()
                } label: {
                    Label("清除文字", systemImage: "xmark.circle")
                }
                .disabled(model.busy || !model.ready || model.text.isEmpty)
            } footer: {
                Text("文字越短越好，太长会在锁屏上被截断。")
            }

            Section {
                Button {
                    app.respring()
                } label: {
                    Label("刷新锁屏", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(model.busy)
            } footer: {
                Text("写入后点「刷新锁屏」，锁屏底部就会显示这段文字；也可以直接重启手机。")
            }
        }
        .navigationTitle("锁屏底部签名文字")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.load() }
        .disabled(model.busy)
        .working(model.busy)
        .alert("锁屏底部签名文字", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("好", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }
}
