import Foundation
import SwiftUI
import UIKit

// MARK: - 远程配置（update.json）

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
    static let cloudConfigURL = URL(string: "https://gggggka.bond/api/v1/public/config")!
    static let cloudMarker = "iphone-theme-config:"

    @Published var latest: UpdateInfo?
    @Published var notice: NoticeInfo? = UpdateCenter.fallbackNotice
    @Published var sheet: FeedSheet?
    @Published private(set) var dismissedSignature: String?

    private let dismissedKey = "notice.inline.dismissed.v2"
    private let dismissedUpdateKey = "update.dismissed"

    private static let fallbackNotice = NoticeInfo(
        id: "welcome-20261216-01",
        title: "公告",
        text: "欢迎大家使用！撒花🎉",
        button: "知道了",
        once: true,
        enabled: true,
        pinned: nil
    )

    init() {
        dismissedSignature = UserDefaults.standard.string(forKey: dismissedKey)
    }

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    var hasUpdate: Bool {
        guard let info = latest, let version = info.version, !version.isEmpty else { return false }
        guard UpdateCenter.isNewer(version, than: currentVersion) else { return false }
        return UserDefaults.standard.string(forKey: dismissedUpdateKey) != version
    }

    var visibleNotice: NoticeInfo? {
        guard let value = notice, value.isVisible, value.signature != dismissedSignature else {
            return nil
        }
        return value
    }

    func dismissUpdate() {
        if let version = latest?.version {
            UserDefaults.standard.set(version, forKey: dismissedUpdateKey)
        }
        sheet = nil
    }

    func closeNotice() {
        sheet = nil
    }

    func dismissNotice() {
        if let signature = notice?.signature {
            dismissedSignature = signature
            UserDefaults.standard.set(signature, forKey: dismissedKey)
        }
        sheet = nil
    }

    func check() async {
        async let cloudNoticeTask = UpdateCenter.cloudNotice()

        let stamp = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: UpdateCenter.feedURL + "?t=" + String(stamp)) else {
            if let cloudNotice = await cloudNoticeTask {
                notice = cloudNotice
            }
            return
        }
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

            if let remoteNotice = info.notice, remoteNotice.isVisible {
                notice = remoteNotice
            } else {
                notice = nil
            }
        } catch {
            // 网络异常时保留内置公告，避免入口直接消失。
        }

        if let cloudNotice = await cloudNoticeTask {
            notice = cloudNotice
        }
    }

    /// 发卡站公开配置中的公告，优先级高于旧 update.json。
    private static func cloudNotice() async -> NoticeInfo? {
        var request = URLRequest(url: cloudConfigURL)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any],
              let scripts = payload["scripts"] as? [[String: Any]] else { return nil }

        for script in scripts {
            guard let code = script["code"] as? String,
                  let markerRange = code.range(of: cloudMarker) else { continue }

            let remainder = code[markerRange.upperBound...]
            let commentEnd = remainder.range(of: "*/")?.lowerBound ?? remainder.endIndex
            var text = String(remainder[..<commentEnd])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let start = text.firstIndex(of: "{"),
                  let finish = text.lastIndex(of: "}"),
                  start < finish else { continue }
            text = String(text[start...finish])

            guard let jsonData = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let noticeObject = object["notice"] as? [String: Any],
                  JSONSerialization.isValidJSONObject(noticeObject),
                  let noticeData = try? JSONSerialization.data(withJSONObject: noticeObject),
                  let info = try? JSONDecoder().decode(NoticeInfo.self, from: noticeData),
                  info.isVisible else { continue }

            return info
        }
        return nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(x.count, y.count)
        for index in 0..<count {
            let left = index < x.count ? x[index] : 0
            let right = index < y.count ? y[index] : 0
            if left != right { return left > right }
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

    var signature: String {
        let identifier = id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let titleText = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bodyText = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return [identifier, titleText, bodyText].joined(separator: "|")
    }

    var displayTitle: String {
        let value = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "公告" : value
    }

    var displayButton: String {
        let value = button?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "知道了" : value
    }

    var previewText: String {
        text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var actionURL: URL? {
        guard let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return URL(string: raw)
    }
}

// MARK: - 首页列表行

struct HomeFeedSection: View {
    @StateObject private var updates = UpdateCenter.shared

    var body: some View {
        Group {
            if updates.hasUpdate {
                Section {
                    Button {
                        updates.sheet = .update
                    } label: {
                        ToolRow(
                            icon: "arrow.down.circle",
                            title: "发现新版本 " + (updates.latest?.version ?? ""),
                            detail: "查看更新内容"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let notice = updates.visibleNotice {
                Section {
                    Button {
                        updates.sheet = .notice
                    } label: {
                        NoticeFeatureRow(notice: notice)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            updates.dismissNotice()
                        } label: {
                            Label("隐藏", systemImage: "eye.slash")
                        }
                    }
                }
            }
        }
        .task { await updates.check() }
    }
}

private struct NoticeFeatureRow: View {
    let notice: NoticeInfo

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.05, green: 0.48, blue: 1.0),
                                     Color(red: 0.10, green: 0.72, blue: 0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(notice.displayTitle)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !notice.previewText.isEmpty {
                    Text(notice.previewText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
        .accessibilityLabel("公告：\(notice.displayTitle)，点开查看详情，左滑隐藏")
    }
}

// MARK: - 居中液态玻璃弹层

struct CenteredFeedOverlay: View {
    @StateObject private var updates = UpdateCenter.shared

    var body: some View {
        ZStack {
            if updates.sheet != nil {
                Color.black.opacity(0.24)
                    .background(.ultraThinMaterial.opacity(0.28))
                    .ignoresSafeArea()
                    .onTapGesture {
                        switch updates.sheet {
                        case .notice:
                            updates.closeNotice()
                        case .update:
                            updates.dismissUpdate()
                        case .none:
                            break
                        }
                    }

                card
                    .padding(.horizontal, 28)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: updates.sheet)
    }

    @ViewBuilder
    private var card: some View {
        switch updates.sheet {
        case .notice:
            NoticeCard(updates: updates)
        case .update:
            UpdateCard(updates: updates)
        case .none:
            EmptyView()
        }
    }
}

private struct CardHeader: View {
    let icon: String
    let title: String
    var tint: Color? = nil
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.05, green: 0.48, blue: 1.0),
                                     Color(red: 0.10, green: 0.72, blue: 0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)

            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct NoticeCard: View {
    @ObservedObject var updates: UpdateCenter
    @State private var textHeight: CGFloat = 0

    private let maxTextHeight = UIScreen.main.bounds.height * 0.42
    private var notice: NoticeInfo? { updates.notice }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "megaphone.fill", title: notice?.displayTitle ?? "公告") {
                updates.closeNotice()
            }

            if let bodyText = notice?.previewText, !bodyText.isEmpty {
                ScrollView(.vertical, showsIndicators: textHeight > maxTextHeight) {
                    Text(bodyText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: CardTextHeightKey.self,
                                                       value: proxy.size.height)
                            }
                        )
                }
                .frame(height: min(max(textHeight, 1), maxTextHeight))
                .onPreferenceChange(CardTextHeightKey.self) { textHeight = $0 }
            }

            if let url = notice?.actionURL {
                Button {
                    UIApplication.shared.open(url)
                } label: {
                    Text(notice?.displayButton ?? "打开链接")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Button {
                    UIPasteboard.general.string = url.absoluteString
                } label: {
                    Text("复制链接")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Button {
                    updates.closeNotice()
                } label: {
                    Text(notice?.displayButton ?? "知道了")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(20)
        .frame(maxWidth: 340, alignment: .leading)
        .facetGlassSurface(cornerRadius: 28, interactive: true)
        .shadow(color: Color.black.opacity(0.18), radius: 28, y: 14)
    }
}

private struct UpdateCard: View {
    @ObservedObject var updates: UpdateCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "arrow.down.circle.fill",
                       title: "新版本 " + (updates.latest?.version ?? "")) {
                updates.dismissUpdate()
            }

            ScrollView {
                Text(updates.latest?.notes ?? "修复若干问题，建议更新。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: UIScreen.main.bounds.height * 0.34)

            if let raw = updates.latest?.url, let url = URL(string: raw) {
                Button {
                    UIApplication.shared.open(url)
                } label: {
                    Text("去下载")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Button {
                    UIPasteboard.general.string = raw
                } label: {
                    Text("复制下载链接")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button {
                updates.dismissUpdate()
            } label: {
                Text("稍后")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: 340, alignment: .leading)
        .facetGlassSurface(cornerRadius: 28, interactive: true)
        .shadow(color: Color.black.opacity(0.18), radius: 28, y: 14)
    }
}

private struct CardTextHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
