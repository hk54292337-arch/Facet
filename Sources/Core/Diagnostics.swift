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
        lines.append("[diag] bundle=\(bundle) os=\(ProcessInfo.processInfo.operatingSystemVersionString) " + Hotd0g.signingSummary())

        let appEnt = entitlements(at: Bundle.main.bundleURL)
        lines.append("[diag] app.appid=\(appEnt?["application-identifier"] as? String ?? "-")")
        lines.append("[diag] app.team=\(appEnt?["com.apple.developer.team-identifier"] as? String ?? "-") siri=\(appEnt?["com.apple.developer.siri"] != nil ? "yes" : "no")")
        let appGroups = groups(appEnt)
        lines.append("[diag] app.groups(\(appGroups.count))=\(appGroups.joined(separator: ","))")

        var extGroups: [String] = []
        if let plugins = Bundle.main.builtInPlugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "appex" {
                let ent = entitlements(at: item)
                let list = groups(ent)
                lines.append("[diag] ext \(item.lastPathComponent) appid=\(ent?["application-identifier"] as? String ?? "-") groups(\(list.count))=\(list.joined(separator: ","))")
                extGroups = list
            }
        }
        if extGroups.isEmpty { lines.append("[diag] ext none found") }
        lines.append("[diag] groupsMatch=\(Set(appGroups) == Set(extGroups) ? "yes" : "no")")

        for (index, group) in appGroups.enumerated() {
            let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            lines.append("[diag] g\(index) \(group) container=\(url?.path ?? "nil")")
        }

        for identifier in ["com.apple.PosterBoard", "com.apple.mobilephone"] {
            let viaQuery = cl_pathForIdentifier(identifier)
            let viaLS = CrossContainer.appContainerPath(identifier)
            lines.append("[diag] \(identifier) query=\(viaQuery ?? "nil") ls=\(viaLS ?? "nil") note=\(cl_lastDiagnostic())")
            if let path = viaQuery ?? viaLS {
                let ok = CrossContainer.grant(path)
                lines.append("[diag] grant=\(ok) code=\(CrossContainer.lastGrantCode) path=\(path)")
            }
        }

        for path in ["/private/var/mobile/Library", "/private/var/mobile/Library/ConfigurationProfiles"] {
            var outcome = "ok"
            do { try Hotd0g.grant(path) } catch { outcome = "\(error)" }
            lines.append("[diag] hotd0g \(path) exists=\(FileManager.default.fileExists(atPath: path) ? "yes" : "no") result=\(outcome)")
        }
        return lines.joined(separator: "\n")
    }

    private static func entitlements(at url: URL) -> [String: Any]? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict["entitlements-dict"] as? [String: Any]
    }

    private static func groups(_ entitlements: [String: Any]?) -> [String] {
        (entitlements?["com.apple.security.application-groups"] as? [String]) ?? []
    }
}
