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
import ObjectiveC

enum FeatureGate {
    /// The cross-container features are confirmed on iOS 26 through 27.2.x.
    /// Apple patches worse_query in later builds.
    static let supported: Bool = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return version.majorVersion == 26 || (version.majorVersion == 27 && version.minorVersion <= 2)
    }()

    static let warning = "仅支持 iOS 26 – 27.2.1。请勿升级系统，升级后这些功能会失效。"

    /// Explains a failed connection without naming the internals.
    static var signingHint: String {
        if CrossContainer.hasSignedGroup {
            let detail = CrossContainer.lastDiagnostic
            return detail.isEmpty ? "请点「重试」重新连接系统目录。" : "诊断：" + detail
        }
        return "当前安装方式的签名没有附带共享权限，这三个功能无法使用。需要保留 App Group 重新签名安装。"
    }
}

enum CrossContainer {
    /// Kept only as the last fallback; the group actually used is read from the
    /// signature, so re-signed builds with another bundle identifier still work.
    static let preferredGroup = "group.com.huami.facet"

    private static var handles: [Int64] = []
    private static var granted: Set<String> = []
    private static let lock = NSLock()

    /// Last problem seen while locating a container, shown on screen so a
    /// failure can be diagnosed without a debugger.
    static private(set) var lastDiagnostic = ""
    static private(set) var lastGrantCode: Int64 = 0
    private static var diagnosticsStarted = false

    /// App Groups present in the running signature.
    static var signedGroups: [String] {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil),
              let groups = value as? [String] else { return [] }
        return groups.filter { $0.hasPrefix("group.") }
    }

    /// True when the signature carries at least one usable App Group.
    static var hasSignedGroup: Bool { !signedGroups.isEmpty }

    /// Every group worth trying, most specific first: the one derived from the
    /// current bundle identifier, then whatever the signature carries, then the
    /// project default.
    private static var groupCandidates: [String] {
        var list: [String] = []
        if let bundle = Bundle.main.bundleIdentifier {
            list.append("group." + bundle)
        }
        for group in signedGroups where !list.contains(group) {
            list.append(group)
        }
        if !list.contains(preferredGroup) {
            list.append(preferredGroup)
        }
        return list
    }

    /// A group that can actually be opened, or the best guess when none can.
    static var appGroup: String {
        for group in groupCandidates {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
                return group
            }
        }
        return groupCandidates.first ?? preferredGroup
    }

    /// Grants this process read and write access to a path outside its sandbox.
    /// Blocking: call from a background task. Handles are kept for the life of
    /// the process, so a granted path stays accessible.
    static func grant(_ path: String, create: Bool = false) -> Bool {
        if granted.contains(path) { return true }
        if canRead(path) {
            remember(path)
            return true
        }
        let altFlags = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
            && path.contains("/Containers/Shared/AppGroup")
        var handle = wq_grant(path, appGroup, altFlags, create)
        lastGrantCode = handle
        if handle < 0, hasSignedGroup, let first = signedGroups.first, appGroup != first {
            // A different signed group sometimes behaves better than the derived one.
            handle = wq_grant(path, first, altFlags, create)
            lastGrantCode = handle
        }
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
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return false }
        if isDir.boolValue {
            return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
        }
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    /// Finds the data container of another app by its identifier. The path is
    /// treated as metadata: containermanagerd and LaunchServices both know it,
    /// and worse_query supplies the extension that makes it readable.
    static func locate(identifier: String) -> String? {
        lastDiagnostic = ""
        if let path = cl_pathForIdentifier(identifier), !path.isEmpty {
            if grant(path) { return path }
            lastDiagnostic = "容器查询定位到 \(path)，但授权失败（\(lastGrantCode)）"
        }
        if let path = appContainerPath(identifier) {
            if grant(path) { return path }
            lastDiagnostic = "LaunchServices 定位到 \(path)，但授权失败（\(lastGrantCode)）"
        }
        if lastDiagnostic.isEmpty {
            lastDiagnostic = cl_lastDiagnostic() + "；LaunchServices 没有返回路径"
        }
        return nil
    }

    /// App containers are listed by LaunchServices. The path is metadata; the
    /// sandbox extension still has to come from worse_query.
    static func appContainerPath(_ identifier: String) -> String? {
        guard !identifier.hasPrefix("group."), !identifier.hasPrefix("systemgroup.") else { return nil }
        guard let cls: AnyObject = NSClassFromString("LSApplicationProxy"),
              let anyClass = cls as? AnyClass else { return nil }
        let selector = NSSelectorFromString("applicationProxyForIdentifier:")
        guard let method = class_getClassMethod(anyClass, selector) else { return nil }
        typealias Fn = @convention(c) (AnyObject, Selector, NSString) -> AnyObject?
        let fn = unsafeBitCast(method_getImplementation(method), to: Fn.self)
        guard let proxy = fn(cls, selector, identifier as NSString) else { return nil }
        guard let url = proxy.value(forKey: "dataContainerURL") as? URL else { return nil }
        return url.path
    }

    /// One-shot dump of everything that matters for a failed connection:
    /// signature groups, whether each group container opens, whether
    /// worse_query works at all, and where each target container was found.
    static func runDiagnosticsOnce() {
        lock.lock()
        let first = !diagnosticsStarted
        diagnosticsStarted = true
        lock.unlock()
        guard first else { return }
        Task.detached(priority: .utility) {
            FacetLog.shared.append(diagnose())
        }
    }

    static func diagnose() -> String {
        var lines: [String] = []
        let bundle = Bundle.main.bundleIdentifier ?? "?"
        lines.append("[diag] bundle=\(bundle) " + Hotd0g.signingSummary())

        let groups = signedGroups
        lines.append("[diag] signedGroups=\(groups.count) [\(groups.joined(separator: ","))]")
        for (index, group) in groups.enumerated() {
            let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            var listable = "no"
            if let path = url?.path {
                listable = ((try? FileManager.default.contentsOfDirectory(atPath: path)) != nil) ? "yes" : "no"
            }
            lines.append("[diag] g\(index) \(group) container=\(url?.path ?? "nil") listable=\(listable)")
        }

        if let group = groups.first,
           let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.path {
            let probe = root + "/Library/Caches/wq_probe"
            let code = wq_grant(probe, group, false, true)
            lines.append("[diag] wq(self,create)=\(code) group=\(group)")
            if code >= 0 { wq_release(code) }
        } else {
            lines.append("[diag] wq(self,create)=skipped (no openable group)")
        }

        for target in ["com.apple.PosterBoard", "com.apple.mobilephone"] {
            let viaQuery = cl_pathForIdentifier(target)
            let viaLS = appContainerPath(target)
            lines.append("[diag] \(target) query=\(viaQuery ?? "nil") (\(cl_lastDiagnostic())) ls=\(viaLS ?? "nil")")
            if let path = viaQuery ?? viaLS {
                let ok = grant(path)
                lines.append("[diag] grant(\(path))=\(ok) code=\(lastGrantCode)")
            }
        }

        for probe in ["/private/var/mobile/Library", "/private/var/mobile/Library/ConfigurationProfiles"] {
            let exists = FileManager.default.fileExists(atPath: probe)
            let hot = (try? Hotd0g.grant(probe)) != nil
            lines.append("[diag] hotd0g(\(probe)) exists=\(exists) granted=\(hot) readable=\(canRead(probe))")
        }
        return lines.joined(separator: "\n")
    }

    /// Writes a file in place. Foundation's atomic temp-file-and-rename is not
    /// always covered by a granted extension, so existing files are opened and
    /// truncated directly.
    static func write(_ data: Data, to path: String) throws {
        // The extension granted for a directory does not always cover the file
        // inside it, so the file itself is granted before anything is written.
        _ = grant(path, create: true)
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
