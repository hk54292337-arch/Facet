// SPDX-License-Identifier: GPL-3.0-only
//
//  ContainerScan.swift
//  Finds another app's data container without asking containermanagerd.
//
//  container_query refuses to describe containers this app does not own, and
//  LaunchServices stopped returning dataContainerURL, so both routes fail for
//  springboard-owned apps such as PosterBoard and MobilePhone. The fallback:
//  once the shared Application directory carries a sandbox extension, the
//  folders inside it are readable UUIDs and each one names its owner in
//  .com.apple.mobile_container_manager.metadata.plist.
//

import Foundation

enum ContainerScan {
    static let dataRoot = "/private/var/mobile/Containers/Data/Application"

    /// Data container of another app, found by reading the metadata plist of
    /// every folder under the shared Application directory.
    static func dataContainer(of identifier: String) -> String? {
        guard CrossContainer.grant(dataRoot) else { return nil }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dataRoot) else { return nil }
        for name in names {
            let directory = dataRoot + "/" + name
            let metadata = directory + "/.com.apple.mobile_container_manager.metadata.plist"
            guard let data = FileManager.default.contents(atPath: metadata),
                  let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                  let plist = object as? [String: Any] else { continue }
            if let owner = plist["MCMMetadataIdentifier"] as? String, owner == identifier {
                return directory
            }
        }
        return nil
    }

    /// Container folders visible through the granted root, or -1 when blind.
    static func visibleCount() -> Int {
        guard CrossContainer.grant(dataRoot) else { return -1 }
        return (try? FileManager.default.contentsOfDirectory(atPath: dataRoot))?.count ?? -1
    }
}
