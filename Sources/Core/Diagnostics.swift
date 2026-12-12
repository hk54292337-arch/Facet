//
//  Diagnostics.swift
//  Facet
//
//  Reports the signing state that decides whether the cross-container tools
//  can work: what the running app was signed with, what its extension was
//  signed with, and whether the two agree.
//

import Foundation
import Security

enum Diagnostics {
    static func report() -> String {
        var lines: [String] = []
        let bundle = Bundle.main.bundleIdentifier ?? "?"
        lines.append("[diag] bundle=" + bundle + " os=" + ProcessInfo.processInfo.operatingSystemVersionString)
        lines.append("[diag] signing " + Hotd0g.signingSummary())

        let appEnt = entitlements(at: Bundle.main.bundleURL)
        let appID = appEnt?["application-identifier"] as? String ?? "-"
        let team = appEnt?["com.apple.developer.team-identifier"] as? String ?? "-"
        let hasSiri = appEnt?["com.apple.developer.siri"] != nil
        lines.append("[diag] app.appid=" + appID)
        lines.append("[diag] app.team=" + team + " siri=" + (hasSiri ? "yes" : "no"))

        let appGroups = groups(appEnt)
        lines.append("[diag] app.groups(" + String(appGroups.count) + ")=" + appGroups.joined(separator: ","))

        var extGroups: [String] = []
        if let plugins = Bundle.main.builtInPlugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "appex" {
                let ent = entitlements(at: item)
                let list = groups(ent)
                let extID = ent?["application-identifier"] as? String ?? "-"
                lines.append("[diag] ext " + item.lastPathComponent + " appid=" + extID
                             + " groups(" + String(list.count) + ")=" + list.joined(separator: ","))
                extGroups = list
            }
        }
        if extGroups.isEmpty {
            lines.append("[diag] ext none found")
        }
        let match = Set(appGroups) == Set(extGroups)
        lines.append("[diag] groupsMatch=" + (match ? "yes" : "no"))

        for (index, group) in appGroups.enumerated() {
            let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            let path = url?.path ?? "nil"
            lines.append("[diag] g" + String(index) + " " + group + " container=" + path)
        }

        for identifier in ["com.apple.PosterBoard", "com.apple.mobilephone"] {
            let viaQuery = cl_pathForIdentifier(identifier)
            let viaLS = CrossContainer.appContainerPath(identifier)
            lines.append("[diag] " + identifier + " query=" + (viaQuery ?? "nil")
                         + " ls=" + (viaLS ?? "nil") + " note=" + cl_lastDiagnostic())
            if let path = viaQuery ?? viaLS {
                let ok = CrossContainer.grant(path)
                lines.append("[diag] grant=" + (ok ? "true" : "false")
                             + " code=" + String(CrossContainer.lastGrantCode) + " path=" + path)
            }
        }

        for path in ["/private/var/mobile/Library", "/private/var/mobile/Library/ConfigurationProfiles"] {
            var outcome = "ok"
            do { try Hotd0g.grant(path) } catch { outcome = String(describing: error) }
            let exists = FileManager.default.fileExists(atPath: path) ? "yes" : "no"
            lines.append("[diag] hotd0g " + path + " exists=" + exists + " result=" + outcome)
        }
        return lines.joined(separator: "\n")
    }

    private static func entitlements(at url: URL) -> [String: Any]? {
        var code: SecStaticCode?
        let status = SecStaticCodeCreateWithPath(url as CFURL, [], &code)
        if status != errSecSuccess { return nil }
        guard let staticCode = code else { return nil }
        var info: CFDictionary?
        let copyStatus = SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &info)
        if copyStatus != errSecSuccess { return nil }
        guard let dict = info as? [String: Any] else { return nil }
        return dict["entitlements-dict"] as? [String: Any]
    }

    private static func groups(_ entitlements: [String: Any]?) -> [String] {
        (entitlements?["com.apple.security.application-groups"] as? [String]) ?? []
    }
}
