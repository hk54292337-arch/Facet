// SPDX-License-Identifier: GPL-3.0-only
//
//  ContainerScan.swift
//  Finds another app's data container the way GestaltX does.
//
//  No lookup service is involved: container_query refuses a single container
//  this app does not own, and LaunchServices stopped returning dataContainerURL.
//  So the inode space of the data volume is walked with fsgetpath, every
//  candidate folder is granted directly through worse_query (create flag on, so
//  no unsupervised stat happens first), and its identity xattr names the owner.
//

import Foundation
import Darwin

enum ContainerScan {
    static let dataRoot = "/private/var/mobile/Containers/Data/Application"
    private static let identityKeys = [
        "com.apple.containermanager.identity",
        "com.apple.containermanager.identifier"
    ]

    /// Data container of another app.
    static func dataContainer(of identifier: String) -> String? {
        if let cached = cachedPath(identifier), isOwner(cached, of: identifier) { return cached }
        if let found = mcmContainer(of: identifier) {
            cache(identifier, found)
            return found
        }
        if let found = scan(identifier) {
            cache(identifier, found)
            return found
        }
        return nil
    }

    /// Container found through containermanagerd's bulk listing, if it answers.
    private static func mcmContainer(of identifier: String) -> String? {
        for path in MCM.appDataPaths() where isOwner(path, of: identifier) { return path }
        return nil
    }

    private static func isOwner(_ path: String, of identifier: String) -> Bool {
        guard acquire(path) else { return false }
        return owner(of: path) == identifier
    }

    /// Bundle identifier recorded inside a container folder.
    ///
    /// The path is granted directly: stat on a container we do not own often
    /// answers ENOENT, which is why the generic grant path gives up before it
    /// ever asks worse_query for a token.
    static func owner(of path: String) -> String? {
        for key in identityKeys {
            var buffer = [CChar](repeating: 0, count: 4096)
            let length = getxattr(path, key, &buffer, buffer.count - 1, 0, XATTR_NOFOLLOW)
            guard length > 0 else { continue }
            let bytes = buffer.prefix(length).map { UInt8(bitPattern: $0) }
            guard let text = String(bytes: bytes, encoding: .utf8), !text.isEmpty else { continue }
            // iOS 26/27 writes a "key: value" document; older builds store the
            // bundle identifier as the value itself.
            for line in text.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("identifier:") {
                    let value = trimmed.dropFirst("identifier:".count)
                        .trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty { return value }
                }
            }
            return text
        }
        let metadata = path + "/.com.apple.mobile_container_manager.metadata.plist"
        guard let data = FileManager.default.contents(atPath: metadata),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let plist = object as? [String: Any] else { return nil }
        return plist["MCMMetadataIdentifier"] as? String
    }

    /// Grants the path itself, trying every group the signature carries.
    static func acquire(_ path: String) -> Bool {
        var groups = CrossContainer.signedGroups
        if !groups.contains(CrossContainer.appGroup) { groups.insert(CrossContainer.appGroup, at: 0) }
        for group in groups {
            let handle = wq_grant(path, group, false, true)
            if handle >= 0 {
                wq_release(handle)
                return true
            }
        }
        return false
    }

    /// Walks the inode space of the data volume, the same way GestaltX does.
    private static func scan(_ identifier: String) -> String? {
        var volume = statfs()
        guard statfs(dataRoot, &volume) == 0 else { return nil }
        let probe = NSTemporaryDirectory() + "/" + UUID().uuidString
        let fd = open(probe, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        defer {
            close(fd)
            unlink(probe)
        }
        var own = stat()
        var ownVolume = statfs()
        guard fstat(fd, &own) == 0, fstatfs(fd, &ownVolume) == 0,
              memcmp(&volume.f_fsid, &ownVolume.f_fsid, MemoryLayout<fsid_t>.size) == 0 else { return nil }
        let upper = own.st_ino &+ 100000
        let deadline = Date().addingTimeInterval(45)
        var buffer = [CChar](repeating: 0, count: 4096)
        var ino: UInt64 = 1
        while ino <= upper {
            if ino % 4096 == 0 && Date() > deadline { break }
            if fsgetpath(&buffer, buffer.count, &volume.f_fsid, ino) > 0 {
                let path = String(cString: buffer)
                if path.hasPrefix(dataRoot + "/"), isOwner(path, of: identifier) { return path }
            }
            ino += 1
        }
        return nil
    }

    private static func cachedPath(_ identifier: String) -> String? {
        UserDefaults.standard.string(forKey: "ContainerScan." + identifier)
    }

    private static func cache(_ identifier: String, _ path: String) {
        UserDefaults.standard.set(path, forKey: "ContainerScan." + identifier)
    }

    /// How many app containers the daemon listed, for the report.
    static func listedCount() -> Int { MCM.appDataPaths().count }

    /// Container folders visible through a direct listing, or -1 when blind.
    static func visibleCount() -> Int {
        guard CrossContainer.grant(dataRoot) else { return -1 }
        return (try? FileManager.default.contentsOfDirectory(atPath: dataRoot))?.count ?? -1
    }
}
