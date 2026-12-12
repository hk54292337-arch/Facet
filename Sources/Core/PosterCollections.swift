// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterCollections.swift
//  Pocket Poster's "Reset Collections", as used by GestaltX: re-apply the current
//  system language through Settings' IPSettingsUtilities so PosterBoard rebuilds
//  its wallpaper collections. This is the fix for applies that succeeded but
//  never showed up in the wallpaper gallery.
//

import Foundation
import ObjectiveC

enum PosterCollections {
    static func currentLanguage() -> String? {
        UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first ?? Locale.preferredLanguages.first
    }

    /// Returns false when the private Settings entry point is not reachable.
    static func reset(language: String) -> Bool {
        if objc_getClass("IPSettingsUtilities") == nil {
            _ = dlopen("/System/Library/PrivateFrameworks/InternationalSupport.framework/InternationalSupport", RTLD_NOW)
        }
        guard let cls = objc_getClass("IPSettingsUtilities") as? NSObject else { return false }
        let selector = NSSelectorFromString("setLanguage:")
        guard cls.responds(to: selector) else { return false }
        _ = cls.perform(selector, with: language)
        return true
    }

    /// Convenience wrapper that reports the outcome to the session log.
    @discardableResult
    static func rebuild() -> Bool {
        guard let language = currentLanguage() else {
            FacetLog.shared.append("[collections] no system language available")
            return false
        }
        let ok = reset(language: language)
        FacetLog.shared.append("[collections] reset with \(language) -> \(ok)")
        return ok
    }
}
