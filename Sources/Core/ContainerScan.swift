// SPDX-License-Identifier: GPL-3.0-only
//
//  ContainerScan.swift
//  Finds another app's data container.
//
//  container_query refuses a single container this app does not own, and
//  LaunchServices stopped returning dataContainerURL. The way through is to
//  iterate every container the daemon lists (MCM), then ask worse_query for a
//  sandbox extension on each candidate and read its metadata plist, which
//  names the owner (MCMMetadataIdentifier).
//

import Foundation

enum ContainerScan {
    static let dataRoot = "/private/var/mobile/Containers/Data/Application"

    /// Data container of another app, resolved by name from the container list.
    static func dataContainer(of identifier: String) -> String? {
        for path in MCM.appDataPaths() {
            if owner(of: path) == identifier { return path }
        }
        return nil
    }

    /// Bundle identifier recorded inside a container folder.
    ///
    /// The path is granted directly: lstat on a container we do not own often
    /// answers ENOENT, which is why the generic grant path gives up before it
    /// ever asks worse_query for a token.
    static func owner(of path: String) -> String? {
        var handle = wq_grant(path, CrossContainer.appGroup, false, true)
        if handle < 0, let first = CrossContainer.signedGroups.first {
            handle = wq_grant(path, first, false, true)
        }
        if handle >= 0 {
            wq_release(handle)
        } else {
            _ = try? Hotd0g.grant(path)
        }
        let metadata = path + "/.com.apple.mobile_container_manager.metadata.plist"
        guard let data = FileManager.default.contents(atPath: metadata),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let plist = object as? [String: Any] else { return nil }
        return plist["MCMMetadataIdentifier"] as? String
    }

    /// How many app containers the daemon listed, for the report.
    static func listedCount() -> Int { MCM.appDataPaths().count }

    /// Container folders visible through a direct listing, or -1 when blind.
    static func visibleCount() -> Int {
        guard CrossContainer.grant(dataRoot) else { return -1 }
        return (try? FileManager.default.contentsOfDirectory(atPath: dataRoot))?.count ?? -1
    }
}
