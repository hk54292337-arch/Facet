// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterBoardLauncher.swift
//  Erosion's completion step for wallpapers: after the descriptors are written,
//  PosterBoard is opened so it re-reads its store, and the user swipes it away in
//  the app switcher. A respring is not required and is less reliable.
//

import Foundation
import ObjectiveC

enum PosterBoardLauncher {
    private static let bundleID = "com.apple.PosterBoard"

    @discardableResult
    static func open() -> Bool {
        _ = dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW)
        guard let anyClass = NSClassFromString("LSApplicationWorkspace") else {
            FacetLog.shared.append("[posterboard] LSApplicationWorkspace unavailable")
            return false
        }
        let workspaceSelector = NSSelectorFromString("defaultWorkspace")
        guard let workspaceMethod = class_getClassMethod(anyClass, workspaceSelector) else { return false }
        typealias WorkspaceFn = @convention(c) (AnyObject, Selector) -> AnyObject?
        let workspaceFn = unsafeBitCast(method_getImplementation(workspaceMethod), to: WorkspaceFn.self)
        guard let workspace = workspaceFn(anyClass as AnyObject, workspaceSelector) else { return false }

        let openSelector = NSSelectorFromString("openApplicationWithBundleID:")
        guard let openMethod = class_getInstanceMethod(object_getClass(workspace), openSelector) else {
            FacetLog.shared.append("[posterboard] openApplicationWithBundleID: unavailable")
            return false
        }
        typealias OpenFn = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let openFn = unsafeBitCast(method_getImplementation(openMethod), to: OpenFn.self)
        let ok = openFn(workspace, openSelector, bundleID as NSString)
        FacetLog.shared.append("[posterboard] open \(bundleID) -> \(ok)")
        return ok
    }
}
