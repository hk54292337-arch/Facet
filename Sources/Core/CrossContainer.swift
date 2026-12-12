// SPDX-License-Identifier: GPL-3.0-only
//
//  CrossContainer.swift
//  Access to containers that belong to other apps and system groups.
//
//  PosterBoard, the Phone app's keypad cache and the configuration-profile
//  group all live outside this app's sandbox. The primary route is worse_query
//  (Taj C / Erosion, GPL-3.0), which needs an App Group in the signature; the
//  hotd0g bookmark route is tried as a fallback.
//

import Foundation
import Security
import Darwin

enum FeatureGate {
    /// The cross-container features are confirmed on iOS 26 through 27.2.x.
    /// Apple patches worse_query in later builds.
    static let supported: Bool = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return version.majorVersion == 26 || (version.majorVersion == 27 && version.minorVersion <= 2)
    }()

    static let warning = "仅支持 iOS 26 – 27.2.1。请勿升级系统，升级后这些功能会失效。"
    static let signingHint = "签名时需要保留 App Group 权限（group.com.huami.facet）。"
}

enum CrossContainer {
    static let preferredGroup = "group.com.huami.facet"

    private static var handles: [Int64] = []
    private static var granted: Set<String> = []
    private static let lock = NSLock()

    /// The App Group this build was signed with, preferring the project's own.
    static var appGroup: String {
        if let task = SecTaskCreateFromSelf(nil),
           let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil),
           let groups = value as? [String] {
            if groups.contains(preferredGroup) { return preferredGroup }
            if let any = groups.first(where: { $0.hasPrefix("group.") }) { return any }
        }
        return preferredGroup
    }

    /// Grants this process read and write access to a path outside its sandbox.
    /// Blocking: call from a background task. Handles are kept for the life of
    /// the process, so a granted path stays accessible.
    static func grant(_ path: String, create: Bool = false) -> Bool {
        // `access()` ignores the sandbox, so readability is tested with a real open or listing.
        if granted.contains(path) { return true }
        if canRead(path) {
            remember(path)
            return true
        }
        let altFlags = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
            && path.contains("/Containers/Shared/AppGroup")
        let handle = wq_grant(path, appGroup, altFlags, create)
        if handle >= 0 {
            lock.lock()
            handles.append(handle)
            lock.unlock()
        }
        if canRead(path) {
            remember(path)
            return true
        }
        if (try? Hotd0g.grant(path)) != nil, canRead(path) {
            remember(path)
            return true
        }
        FacetLog.shared.append("[access] grant failed: \(path)")
        return false
    }

    private static func remember(_ path: String) {
        lock.lock()
        granted.insert(path)
        lock.unlock()
    }

    private static func canRead(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        if (info.st_mode & S_IFMT) == S_IFDIR {
            return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
        }
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    /// Finds the data container of another app or system group by its identifier.
    static func locate(identifier: String) -> String? {
        let fm = FileManager.default
        let roots = [
            "/private/var/mobile/Containers/Shared/AppGroup",
            "/private/var/mobile/Containers/Data/Application",
        ]
        for root in roots {
            guard grant(root), let children = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for child in children where !child.hasPrefix(".") {
                let path = root + "/" + child
                guard containerIdentifier(at: path) == identifier else { continue }
                if grant(path) { return path }
            }
        }
        return nil
    }

    private static func containerIdentifier(at path: String) -> String? {
        let fm = FileManager.default
        let metadata = path + "/.com.apple.mobile_container_manager.metadata.plist"
        if let data = fm.contents(atPath: metadata),
           let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
           let identifier = dict["MCMMetadataIdentifier"] as? String, !identifier.isEmpty {
            return identifier
        }
        var buffer = [CChar](repeating: 0, count: 512)
        let length = getxattr(path, "com.apple.mobile_container_manager_identifier", &buffer, buffer.count, 0, 0)
        if length > 0 { return String(cString: buffer) }
        return nil
    }

    /// Writes a file in place. Foundation's atomic temp-file-and-rename is not
    /// always covered by a granted extension, so existing files are opened and
    /// truncated directly.
    static func write(_ data: Data, to path: String) throws {
        if FileManager.default.fileExists(atPath: path) {
            let fd = open(path, O_WRONLY | O_TRUNC)
            if fd >= 0 {
                defer { close(fd) }
                var complete = true
                data.withUnsafeBytes { raw in
                    var remaining = raw.count
                    var cursor = raw.baseAddress
                    while remaining > 0 {
                        let written = Darwin.write(fd, cursor, remaining)
                        if written <= 0 { complete = false; break }
                        remaining -= written
                        cursor = cursor?.advanced(by: written)
                    }
                }
                fsync(fd)
                if complete { return }
            }
        }
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
