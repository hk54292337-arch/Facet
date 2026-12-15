import Foundation
import SwiftUI
import UIKit

// MARK: - 远程配置（update.json）

/// 远程公告：首页顶部常驻喇叭条，不再启动弹窗。
struct NoticeInfo: Codable {
    var id: String?
    var title: String?
    var text: String?
    var button: String?
    var url: String?
    var once: Bool?
    var enabled: Bool?
    var pinned: Bool?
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

    /// 小卡片关闭后，顶部喇叭条仍然保留；公告由远程 JSON 控制下线。
    func closeNotice() {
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
            }

            if let n = info.notice, n.isVisible {
                notice = n
            } else {
                notice = nil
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

extension NoticeInfo {
    var isVisible: Bool {
        if enabled == false { return false }
        let titleText = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bodyText = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !titleText.isEmpty || !bodyText.isEmpty
    }

    var displayTitle: String {
        let value = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "公告" : value
    }

    var displayButton: String {
        let value = button?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "知道了" : value
    }

    var actionURL: URL? {
        guard let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
}

// MARK: - 顶部常驻提示条

struct UpdateBanner: View {
    @StateObject private var updates = UpdateCenter.shared

    var body: some View {
        if updates.hasUpdate || updates.notice != nil {
            VStack(spacing: 8) {
                if updates.hasUpdate {
                    updateButton
                }

                if let notice = updates.notice {
                    noticeButton(notice)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .task { await updates.check() }
            .sheet(item: $updates.sheet) { kind in
                switch kind {
                case .update:
                    UpdateSheet()
                case .notice:
                    NoticeSheet()
                }
            }
        } else {
            Color.clear.frame(height: 0)
                .task { await updates.check() }
        }
    }

    private var updateButton: some View {
        Button {
            updates.sheet = .update
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.blue)

                Text("发现新版本 " + (updates.latest?.version ?? ""))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 6)

                Text("查看")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .facetGlassSurface(cornerRadius: 18, interactive: true, tint: Color.blue.opacity(0.06))
        }
        .buttonStyle(.plain)
    }

    private func noticeButton(_ notice: NoticeInfo) -> some View {
        Button {
            updates.sheet = .notice
        } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.blue, Color.cyan],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 30, height: 30)
                .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text(notice.displayTitle)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let body = notice.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !body.isEmpty {
                        Text(body)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .facetGlassSurface(cornerRadius: 20, interactive: true, tint: Color.blue.opacity(0.05))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("公告：\(notice.displayTitle)，点开查看详情")
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - 更新详情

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

// MARK: - 公告小卡片（高度随文字自适应，不全屏）

private struct NoticeTextHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct NoticeContainerHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct NoticeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var updates = UpdateCenter.shared
    @State private var textHeight: CGFloat = 0
    @State private var containerHeight: CGFloat = 190

    private let maxTextHeight = UIScreen.main.bounds.height * 0.42

    private var notice: NoticeInfo? { updates.notice }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.blue, Color.cyan],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 32, height: 32)

                Text(notice?.displayTitle ?? "公告")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }

            if let body = notice?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
               !body.isEmpty {
                ScrollView(.vertical, showsIndicators: textHeight > maxTextHeight) {
                    Text(body)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: NoticeTextHeightKey.self,
                                    value: proxy.size.height
                                )
                            }
                        )
                }
                .frame(height: min(max(textHeight, 1), maxTextHeight))
            }

            if let url = notice?.actionURL {
                Button {
                    UIApplication.shared.open(url)
                } label: {
                    HStack {
                        Text(notice?.displayButton ?? "打开链接")
                            .fontWeight(.semibold)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    UIPasteboard.general.string = url.absoluteString
                } label: {
                    Text("复制链接")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
            } else {
                Button {
                    close()
                } label: {
                    Text(notice?.displayButton ?? "知道了")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: NoticeContainerHeightKey.self,
                    value: proxy.size.height
                )
            }
        )
        .onPreferenceChange(NoticeTextHeightKey.self) { height in
            textHeight = height
        }
        .onPreferenceChange(NoticeContainerHeightKey.self) { height in
            guard height > 0 else { return }
            containerHeight = height
        }
        .presentationDetents([.height(max(containerHeight, 170))])
        .presentationDragIndicator(.visible)
    }

    private func close() {
        updates.closeNotice()
        dismiss()
    }
}
