// SPDX-License-Identifier: GPL-3.0-only
//
//  FacetApp.swift
//

import SwiftUI

@main
struct FacetApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var springboard = SpringBoardModel()
    @StateObject private var statusBar = StatusBarModel()
    @StateObject private var tones = ToneModel()
    @StateObject private var iconTheme = IconThemeModel()
    @StateObject private var badges = BadgeModel()
    @StateObject private var homeOrganizer = HomeOrganizerModel()

    init() {
        Hotd0g.consumeSavedTokens()
    }

    var body: some Scene {
        WindowGroup {
            // CoolDesktop: the app now opens on the CoolDesktop shell. The
            // original Facet RootView and its environment objects are kept so
            // the unchanged icon engine and optional legacy screens still work.
            CoolDesktopRootView()
                .environmentObject(model)
                .environmentObject(springboard)
                .environmentObject(statusBar)
                .environmentObject(tones)
                .environmentObject(iconTheme)
                .environmentObject(badges)
                .environmentObject(homeOrganizer)
        }
    }
}
