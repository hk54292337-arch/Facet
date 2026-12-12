// SPDX-License-Identifier: GPL-3.0-only
//
//  MCM.swift
//  Bulk listing of every container containermanagerd knows about.
//
//  Asking for one container by identifier is refused for apps we do not own,
//  but iterating a class without identifiers answers with everything the
//  daemon is willing to describe. Same call Erosion uses for its file manager.
//

import Foundation
import Darwin

enum MCM {
    private typealias CreateFn = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias SetU64Fn = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
    private typealias IterateFn = @convention(c) (UnsafeMutableRawPointer?, @convention(block) (UnsafeMutableRawPointer?) -> Bool) -> Void
    private typealias FreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias GetPathFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?

    /// Every container path the daemon returns for classes 1 through 14.
    static func allPaths() -> [String] {
        guard let handle = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW) else { return [] }
        defer { dlclose(handle) }
        guard let create = dlsym(handle, "container_query_create"),
              let setClass = dlsym(handle, "container_query_set_class"),
              let iterate = dlsym(handle, "container_query_iterate_results_sync"),
              let freeQuery = dlsym(handle, "container_query_free"),
              let getPath = dlsym(handle, "container_object_get_path") else { return [] }
        let createFn = unsafeBitCast(create, to: CreateFn.self)
        let setClassFn = unsafeBitCast(setClass, to: SetU64Fn.self)
        let iterateFn = unsafeBitCast(iterate, to: IterateFn.self)
        let freeFn = unsafeBitCast(freeQuery, to: FreeFn.self)
        let pathFn = unsafeBitCast(getPath, to: GetPathFn.self)

        var paths: [String] = []
        for cls in 1...14 {
            guard let query = createFn() else { continue }
            setClassFn(query, UInt64(cls))
            iterateFn(query) { object in
                if let raw = pathFn(object) {
                    paths.append(String(cString: raw))
                }
                return true
            }
            freeFn(query)
        }
        return paths
    }

    /// Data containers of installed apps, the folders worth identifying.
    static func appDataPaths() -> [String] {
        allPaths().filter { $0.contains("/Containers/Data/Application/") }
    }
}
