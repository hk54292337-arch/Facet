// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterBoardLauncher.swift
//  Erosion's completion step: after the descriptors are written, PosterBoard is
//  opened so it re-reads its store, then the user swipes it away. Three launch
//  routes are tried because the first one is not guaranteed to be allowed.
//

import Foundation
import ObjectiveC

enum PosterBoardLauncher {
    static let bundleID = "com.apple.PosterBoard"

    @discardableResult
    static func open() -> Bool {
        if openViaLaunchServices() { return true }
        if openViaFrontBoard() { return true }
        if openViaSpringBoard() { return true }
        FacetLog.shared.append("[posterboard] every launch route failed")
        return false
    }

    private static func openViaLaunchServices() -> Bool {
        _ = dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW)
        guard let anyClass = NSClassFromString("LSApplicationWorkspace") else { return false }
        let workspaceSelector = NSSelectorFromString("defaultWorkspace")
        guard let workspaceMethod = class_getClassMethod(anyClass, workspaceSelector) else { return false }
        typealias WorkspaceFn = @convention(c) (AnyObject, Selector) -> AnyObject?
        let workspaceFn = unsafeBitCast(method_getImplementation(workspaceMethod), to: WorkspaceFn.self)
        guard let workspace = workspaceFn(anyClass as AnyObject, workspaceSelector) else { return false }

        let openSelector = NSSelectorFromString("openApplicationWithBundleID:")
        guard let openMethod = class_getInstanceMethod(object_getClass(workspace), openSelector) else { return false }
        typealias OpenFn = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let openFn = unsafeBitCast(method_getImplementation(openMethod), to: OpenFn.self)
        let ok = openFn(workspace, openSelector, bundleID as NSString)
        FacetLog.shared.append("[posterboard] LaunchServices -> \(ok)")
        return ok
    }

    private static func openViaFrontBoard() -> Bool {
        _ = dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_NOW)
        guard let anyClass = NSClassFromString("FBSSystemService") else { return false }
        let sharedSelector = NSSelectorFromString("sharedService")
        guard let sharedMethod = class_getClassMethod(anyClass, sharedSelector) else { return false }
        typealias SharedFn = @convention(c) (AnyObject, Selector) -> AnyObject?
        let sharedFn = unsafeBitCast(method_getImplementation(sharedMethod), to: SharedFn.self)
        guard let service = sharedFn(anyClass as AnyObject, sharedSelector) else { return false }

        let selector = NSSelectorFromString("openApplication:options:withResult:")
        guard let method = class_getInstanceMethod(object_getClass(service), selector) else {
            FacetLog.shared.append("[posterboard] FrontBoard selector missing")
            return false
        }
        typealias OpenFn = @convention(c) (AnyObject, Selector, NSString, NSDictionary, AnyObject?) -> Void
        let fn = unsafeBitCast(method_getImplementation(method), to: OpenFn.self)
        fn(service, selector, bundleID as NSString, [:] as NSDictionary, nil)
        FacetLog.shared.append("[posterboard] FrontBoard requested")
        return true
    }

    private static func openViaSpringBoard() -> Bool {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_NOW),
              let symbol = dlsym(handle, "SBSLaunchApplicationWithIdentifier") else {
            FacetLog.shared.append("[posterboard] SpringBoard symbol missing")
            return false
        }
        typealias LaunchFn = @convention(c) (CFString, Bool) -> Int32
        let launch = unsafeBitCast(symbol, to: LaunchFn.self)
        let status = launch(bundleID as CFString, false)
        FacetLog.shared.append("[posterboard] SpringBoard -> \(status)")
        return status == 0
    }
}
