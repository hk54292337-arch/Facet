import Foundation
import SwiftUI
import UIKit

struct UpdateInfo: Codable, Identifiable {
    var id: String { version }
    let version: String
    var notes: String?
    var url: String?
    var force: Bool?
}

@MainActor
final class UpdateCenter: ObservableObject {
    static let shared = UpdateCenter()
    static let feedURL = "https://gggggka.bond/app/update.json"

    @Published var latest: UpdateInfo?
    @Published var showSheet = false

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    var hasUpdate: Bool {
        guard let info = latest else { return false }
        guard UpdateCenter.isNewer(info.version, than: currentVersion) else { return false }
        return UserDefaults.standard.string(forKey: "update.dismissed") != info.version
    }

    func dismiss() {
        if let v = latest?.version {
            UserDefaults.standard.set(v, forKey: "update.dismissed")
        }
        showSheet = false
    }

    func check() async {
        guard let url = URL(string: UpdateCenter.feedURL) else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            latest = try JSONDecoder().decode(UpdateInfo.self, from: data)
        } catch {
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        let n = max(x.count, y.count)
        var i = 0
        while i < n {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
            i += 1
        }
        return false
    }
}

struct UpdateBanner: View {
    @StateObject private var updates = UpdateCenter.shared

    var body: some View {
        Group {
            if updates.hasUpdate {
                Button {
                    updates.showSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("发现新版本 " + (updates.latest?.version ?? ""))
                            .font(.footnote.weight(.semibold))
                        Spacer(minLength: 6)
                        Text("查看")
                            .font(.caption2)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(Color.blue)
                }
                .buttonStyle(.plain)
            }
        }
        .task { await updates.check() }
        .sheet(isPresented: $updates.showSheet) { UpdateSheet() }
    }
}

struct UpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var updates = UpdateCenter.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("新版本 " + (updates.latest?.version ?? ""))
                        .font(.title3.weight(.bold))
                    Text(updates.latest?.notes ?? "修复若干问题，建议更新。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let text = updates.latest?.url, let url = URL(string: text) {
                        Button {
                            UIApplication.shared.open(url)
                        } label: {
                            Text("去下载")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            UIPasteboard.general.string = text
                        } label: {
                            Text("复制下载链接")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(20)
            }
            .navigationTitle("应用更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("稍后") {
                        updates.dismiss()
                        dismiss()
                    }
                }
            }
        }
    }
}
