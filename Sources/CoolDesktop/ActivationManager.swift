// SPDX-License-Identifier: GPL-3.0-only
//
//  ActivationManager.swift
//  CoolDesktop
//
//  Card-key activation client. Configure the server with the Info.plist key
//  "CoolDesktopActivationURL" (or edit `serverBaseURL` in Settings). When the
//  value is empty the app runs in local test mode and accepts COOL-TEST only.
//

import Foundation
import SwiftUI
import UIKit

struct ActivationRequest: Codable {
    let code: String
    let udid: String
    let bundleId: String
}

struct ActivationVerifyRequest: Codable {
    let code: String
    let udid: String
}

struct ActivationResponse: Codable {
    let ok: Bool
    let message: String
    let code: String?
    let udid: String?
    let expiresAt: String?
}

@MainActor
final class ActivationManager: ObservableObject {
    @Published var code: String = ""
    @Published var activated: Bool = false
    @Published var statusText: String = "未激活"
    @Published var busy: Bool = false
    @Published var serverBaseURL: String

    private let defaults = UserDefaults.standard
    private let codeKey = "cool.activation.code"
    private let okKey = "cool.activation.ok"
    private let statusKey = "cool.activation.status"
    private let expiresKey = "cool.activation.expires"

    static let testCode = "COOL-TEST"

    var deviceID: String {
        UIDevice.current.identifierForVendor?.uuidString ?? "unknown-device"
    }

    var isTestMode: Bool {
        serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init() {
        let infoURL = (Bundle.main.object(forInfoDictionaryKey: "CoolDesktopActivationURL") as? String) ?? ""
        serverBaseURL = infoURL
        code = defaults.string(forKey: codeKey) ?? ""
        activated = defaults.bool(forKey: okKey)
        statusText = defaults.string(forKey: statusKey) ?? (activated ? "已激活" : "未激活")
        Task { await verifyStoredIfNeeded() }
    }

    func activate() async {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else {
            fail("请输入卡密")
            return
        }
        guard !busy else { return }
        busy = true
        defer { busy = false }

        if isTestMode {
            if clean == Self.testCode {
                succeed(code: clean, expiresAt: nil, message: "本地测试模式：已解锁（COOL-TEST）")
            } else {
                fail("尚未配置激活服务器。本地测试模式请输入 \(Self.testCode)")
            }
            return
        }

        do {
            let response = try await post(
                path: "/api/activate",
                body: ActivationRequest(
                    code: clean,
                    udid: deviceID,
                    bundleId: Bundle.main.bundleIdentifier ?? "com.huami.facet"
                )
            )
            if response.ok {
                succeed(code: clean, expiresAt: response.expiresAt, message: response.message)
            } else {
                fail(response.message.isEmpty ? "激活失败" : response.message)
            }
        } catch {
            fail("连接激活服务器失败：\(error.localizedDescription)")
        }
    }

    func deactivate() {
        code = ""
        activated = false
        statusText = "未激活"
        defaults.removeObject(forKey: codeKey)
        defaults.set(false, forKey: okKey)
        defaults.removeObject(forKey: statusKey)
        defaults.removeObject(forKey: expiresKey)
    }

    func verifyStoredIfNeeded() async {
        guard activated, !code.isEmpty, !isTestMode else { return }
        do {
            let response = try await post(
                path: "/api/verify",
                body: ActivationVerifyRequest(code: code, udid: deviceID)
            )
            if response.ok {
                statusText = response.message.isEmpty ? "已激活" : response.message
                defaults.set(statusText, forKey: statusKey)
            } else {
                activated = false
                defaults.set(false, forKey: okKey)
                statusText = response.message.isEmpty ? "激活已失效，请重新输入卡密" : response.message
                defaults.set(statusText, forKey: statusKey)
            }
        } catch {
            // Offline: keep the last known state; the server will be checked
            // again next launch.
            statusText = "已激活（离线，未能连接服务器）"
        }
    }

    // MARK: - Helpers

    private func succeed(code: String, expiresAt: String?, message: String) {
        self.code = code
        activated = true
        statusText = message.isEmpty ? "已激活" : message
        defaults.set(code, forKey: codeKey)
        defaults.set(true, forKey: okKey)
        defaults.set(statusText, forKey: statusKey)
        if let expiresAt { defaults.set(expiresAt, forKey: expiresKey) }
    }

    private func fail(_ message: String) {
        activated = false
        statusText = message
        defaults.set(false, forKey: okKey)
        defaults.set(message, forKey: statusKey)
    }

    private func post<T: Encodable>(path: String, body: T) async throws -> ActivationResponse {
        let base = serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: base + path) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ActivationResponse.self, from: data)
    }
}
