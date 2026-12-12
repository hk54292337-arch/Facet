// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterBoardFix.swift
//  PosterBoard on iOS 27 reads Collections descriptors from two provider
//  folders, and only re-reads them after the refresh key is set. Writing one
//  folder and nothing else produces exactly the "applied, but the gallery shows
//  an empty tile" symptom, so this mirrors the descriptor into the second
//  provider and sets Gester's PBF_RESET_FILE_PROTECTIONS flag.
//

import Foundation

enum PosterBoardFix {
    private static let storeName = "PRBPosterExtensionDataStore"

    /// Extra provider folders PosterBoard may read the same descriptor from.
    private static let alternates: [PBTarget: [String]] = [
        .wpKit: ["com.apple.Posters.CollectionsPosterApp"]
    ]

    static func finish(packages: [WallpaperPackage], container: String, store: URL) {
        mirror(packages: packages, container: container, store: store)
        markRefresh(container: container)
    }

    static func descriptorsDir(container: String, extensionID: String) -> String {
        let root = container + "/Library/Application Support/" + storeName
        var version = "61"
        if let children = try? FileManager.default.contentsOfDirectory(atPath: root),
           let highest = children.compactMap({ Int($0) }).max() {
            version = String(highest)
        }
        return root + "/" + version + "/Extensions/" + extensionID + "/descriptors"
    }

    private static func mirror(packages: [WallpaperPackage], container: String, store: URL) {
        let fm = FileManager.default
        for package in packages {
            guard let identifiers = alternates[package.target] else { continue }
            for identifier in identifiers {
                let directory = descriptorsDir(container: container, extensionID: identifier)
                try? fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
                guard CrossContainer.grant(directory) else { continue }
                for name in package.descriptors {
                    let source = store.appendingPathComponent(package.folder).appendingPathComponent(name)
                    let destination = directory + "/" + UUID().uuidString
                    guard !fm.fileExists(atPath: destination) else { continue }
                    try? fm.copyItem(atPath: source.path, toPath: destination)
                }
            }
        }
    }

    /// Merges the refresh flag into PosterBoard's preferences instead of
    /// replacing the file.
    private static func markRefresh(container: String) {
        let path = container + "/Library/Preferences/com.apple.PosterBoard.unprotectedUserDefaults.plist"
        let fm = FileManager.default
        guard CrossContainer.grant(path, create: true)
            || CrossContainer.grant(container + "/Library/Preferences") else {
            return
        }
        var values: [String: Any] = [:]
        if let data = fm.contents(atPath: path),
           let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let dictionary = object as? [String: Any] {
            values = dictionary
        }
        values["PBF_RESET_FILE_PROTECTIONS"] = true
        guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) else {
            return
        }
        try? CrossContainer.write(data, to: path)
    }
}
