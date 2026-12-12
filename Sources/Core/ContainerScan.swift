// SPDX-License-Identifier: GPL-3.0-only
//
//  ContainerScan.swift
//  Finds another app's data container.
//
//  container_query refuses a single container this app does not own, and
//  LaunchServices stopped returning dataContainerURL, so both routes fail for
//  springboard-owned apps such as PosterBoard and MobilePhone. The way through:
//  iterate every container the daemon is willing to list, then read each
//  folder's .com.apple.mobile_container_manager.metadata.plist, which names
//  its owner (MCMMetadataIdentifier).
//

import Foundation

enum ContainerScan {
    static let dataRoot = "/private/var/mobile/Containers/Data/Application"

    /// Data container of another app, resolved by name from the container list.
    static func dataContainer(of identifier: String) -> String? {
        for path in MCM.appDataPaths() {
            if owner(of: path) == identifier { return path }
        }
        // Fallback for the case where the list is empty but the folder is
        // already reachable through a sandbox extension.
        guard CrossContainer.grant(dataRoot),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dataRoot) else { return nil }
        for name in names {
            let directory = dataRoot + "/" + name
            if owner(of: directory) == identifier { return directory }
        }
        return nil
    }

    /// Bundle identifier recorded inside a container folder.
    static func owner(of path: String) -> String? {
        guard CrossContainer.grant(path) else { return nil }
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
