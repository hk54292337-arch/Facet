import Foundation
import SwiftUI
import UIKit

// MARK: - 远程配置（update.json）

/// 远程公告：可单独发消息，不绑定版本号。
struct NoticeInfo: Codable {
    var id: String
    var title: String?
    var text: String?
    var button: String?
    var url: String?
    var once: Bool?
}

struct UpdateInfo: Codable, Identifiable {
    var id: String { version ?? notice?.id ?? "feed" }
    var version: String?
    var notes: String?
    var url: String?
    var force: Bool?
    var notice: NoticeInfo?
}

enum FeedSheet: String, Identifiable {
    case update
    case notice

    var id: String { rawValue }
}

@MainActor
final class UpdateCenter: ObservableObject {
    static let shared = UpdateCenter()
    static let feedURL = "https://gggggka.bond/app/update.json"

    @Published var latest: UpdateInfo?
    @Published var notice: NoticeInfo?
    @Published var sheet: FeedSheet?

    private let seenKey = "feed.seen.id"
    private let dismissedKey = "update.dismissed"

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    var hasUpdate: Bool {
        guard let info = latest, let v = info.version, !v.isEmpty else { return false }
        guard UpdateCenter.isNewer(v, than: currentVersion) else { return false }
        return UserDefaults.standard.string(forKey: dismissedKey) != v
    }

    func dismissUpdate() {
        if let v = latest?.version { UserDefaults.standard.set(v, forKey: dismissedKey) }
        sheet = nil
    }

    func dismissNotice() {
        if let id = notice?.id, !id.isEmpty { UserDefaults.standard.set(id, forKey: seenKey) }
        sheet = nil
    }

    /// 拉取远端配置：加时间戳避开 CDN 缓存。
    func check() async {
        let stamp = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: UpdateCenter.feedURL + "?t=" + String(stamp)) else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let info = try JSONDecoder().decode(UpdateInfo.self, from: data)
            latest = info
            if hasUpdate {
                sheet = .update
                return
            }
            if let n = info.notice, !n.id.isEmpty {
                let seen = UserDefaults.standard.string(forKey: seenKey)
                if n.once == false || seen != n.id {
                    notice = n
                    sheet = .notice
                }
            }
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

// MARK: - 顶部提示条

struct UpdateBanner: View {
    @StateObject private var updates = UpdateCenter.shared

    var body: some View {
        Group {
            if updates.hasUpdate {
                Button {
                    updates.sheet = .update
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
        .sheet(item: $updates.sheet) { kind in
            switch kind {
            case .update:
                UpdateSheet()
            case .notice:
                NoticeSheet()
            }
        }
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
                        updates.dismissUpdate()
                        dismiss()
                    }
                }
            }
        }
    }
}

struct NoticeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var updates = UpdateCenter.shared

    private var notice: NoticeInfo? { updates.notice }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(notice?.title ?? "公告")
                        .font(.title3.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(notice?.text ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let raw = notice?.url, !raw.isEmpty, let url = URL(string: raw) {
                        Button {
                            UIApplication.shared.open(url)
                        } label: {
                            Text(notice?.button ?? "去下载")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            UIPasteboard.general.string = raw
                        } label: {
                            Text("复制链接")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("公告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(notice?.url == nil ? (notice?.button ?? "知道了") : "知道了") {
                        updates.dismissNotice()
                        dismiss()
                    }
                }
            }
        }
    }
}
