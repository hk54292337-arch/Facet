// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterMarks.swift
//  Remembers which descriptor folders this app wrote into PosterBoard's store so
//  "remove" only touches our own wallpapers. Deleting a provider's whole
//  descriptors directory also deletes the system wallpapers iOS keeps there,
//  which is what wipes the gallery.
//

import Foundation

enum PosterMarks {
    private static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PosterBoard", isDirectory: true)
            .appendingPathComponent("applied.json")
    }

    private static func load() -> [String: [String]] {
        guard let data = FileManager.default.contents(atPath: fileURL.path),
              let map = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return map
    }

    private static func save(_ map: [String: [String]]) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func record(directory: String, name: String) {
        var map = load()
        var names = map[directory] ?? []
        if !names.contains(name) { names.append(name) }
        map[directory] = names
        save(map)
    }

    static func names(for directory: String) -> [String] {
        load()[directory] ?? []
    }

    /// Deletes only the folders this app wrote, then forgets them.
    @discardableResult
    static func removeAllApplied() -> Int {
        let fm = FileManager.default
        var removed = 0
        var map = load()
        for (directory, names) in map {
            for name in names where (try? fm.removeItem(atPath: directory + "/" + name)) != nil {
                removed += 1
            }
            map[directory] = []
        }
        save(map)
        FacetLog.shared.append("[posterboard] removed \(removed) descriptors written by this app")
        return removed
    }
}
