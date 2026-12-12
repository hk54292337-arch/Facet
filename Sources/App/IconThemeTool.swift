// SPDX-License-Identifier: GPL-3.0-only
//
//  IconThemeTool.swift
//  Custom app icons via WebClips + automatic in-place swap in IconState.plist.
//  One page, one flow: pick the app, type the Home Screen name, pick the
//  artwork, tap Apply once. The WebClip then carries the new name and icon,
//  and the original app moves into the App Library.
//

import SwiftUI
import PhotosUI
import UIKit

struct IconThemeTool: View {
    @EnvironmentObject private var model: IconThemeModel
    @EnvironmentObject private var app: AppModel
    @State private var showEditor = false
    @State private var confirmRestoreAll = false

    var body: some View {
        List {
            Section {
                Button {
                    showEditor = true
                } label: {
                    Label(L("Add Custom Icon"), systemImage: "plus.app")
                }
                .disabled(model.busy)
            }

            if !model.records.isEmpty {
                Section(L("Themed Icons")) {
                    ForEach(model.records) { rec in
                        HStack(spacing: 12) {
                            IconThumb(data: IconThemeStore.shared.thumbnailData(for: rec))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.title)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(rec.bundleID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Button(L("Restore"), role: .destructive) {
                                Task { await model.restore(rec) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(model.busy)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            if model.hasLayoutBackup || !model.records.isEmpty {
                Section {
                    Button(role: .destructive) {
                        confirmRestoreAll = true
                    } label: {
                        Label(L("Restore All & Original Layout"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                } footer: {
                    Text("恢复时会先移除所有替身图标（WebClip），再把桌面布局还原成原来的样子。")
                }
            }
        }
        .navigationTitle(L("Custom App Icons"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshApps() }
        .sheet(isPresented: $showEditor) {
            IconThemeEditorSheet(homeApps: model.homeApps) { bundleID, title, png, hideOriginal in
                Task { await model.apply(bundleID: bundleID, title: title, iconPNG: png, hideOriginal: hideOriginal) }
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.offerRespring = false } }
        )) {
            if model.offerRespring {
                Button(L("Refresh SpringBoard")) {
                    model.alertMessage = nil
                    model.offerRespring = false
                    app.respring()
                }
                Button(L("Later"), role: .cancel) {
                    model.alertMessage = nil
                    model.offerRespring = false
                }
            } else {
                Button(L("OK")) { model.alertMessage = nil }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .background(
            Color.clear.alert(L("Restore all custom icons?"), isPresented: $confirmRestoreAll) {
                Button(L("Restore"), role: .destructive) {
                    Task { await model.restoreAll() }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("This removes all Facet WebClips and restores your original Home Screen layout."))
            }
        )
    }
}

private struct IconThumb: View {
    let data: Data?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(uiColor: .secondarySystemFill))
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "app").foregroundStyle(.secondary)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Editor & Interactive Square Crop

private struct IconThemeEditorSheet: View {
    let homeApps: [HomeScreenApp]
    let onApply: (String, String, Data, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var bundleID = ""
    @State private var title = ""
    @State private var selectedAppName = ""
    @State private var showAppPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var normalized: UIImage?
    @State private var zoom: CGFloat = 1.0
    @State private var lastZoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var viewportSize: CGSize = .zero
    @State private var isInteracting = false
    @State private var rendering = false

    private let minZoom: CGFloat = 1.0
    private let maxZoom: CGFloat = 5.0

    private var canApply: Bool {
        !bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        normalized != nil && !rendering
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showAppPicker = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.grid.2x2")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bundleID.isEmpty ? "选择要换图标的 App" : (selectedAppName.isEmpty ? bundleID : selectedAppName))
                                    .foregroundStyle(.primary)
                                Text(bundleID.isEmpty ? "从桌面已安装的应用里选" : bundleID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "textformat")
                            .foregroundStyle(Color.accentColor)
                        TextField("桌面显示名称（默认原 App 名）", text: $title)
                    }
                } header: {
                    Text("App 与桌面名称")
                } footer: {
                    Text("选好 App 后这里会自动填上原 App 名，你可以改成任意想显示的名字。名称和图标一起生效。")
                }

                Section {
                    if let img = normalized {
                        HStack {
                            Spacer()
                            GeometryReader { geo in
                                let vp = geo.size
                                ZStack {
                                    Color(uiColor: .secondarySystemBackground)
                                    let base = max(vp.width / img.size.width, vp.height / img.size.height)
                                    let w = img.size.width * base * zoom
                                    let h = img.size.height * base * zoom
                                    Image(uiImage: img)
                                        .resizable()
                                        .frame(width: w, height: h)
                                        .offset(offset)
                                }
                                .frame(width: vp.width, height: vp.height)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: vp.width * 0.225, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: vp.width * 0.225, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(isInteracting ? 0.35 : 0.12), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            isInteracting = true
                                            let candidate = CGSize(
                                                width: lastOffset.width + value.translation.width,
                                                height: lastOffset.height + value.translation.height
                                            )
                                            offset = clampedOffset(candidate, zoom: zoom, viewport: vp)
                                        }
                                        .onEnded { _ in
                                            lastOffset = offset
                                            isInteracting = false
                                        }
                                )
                                .simultaneousGesture(
                                    MagnificationGesture()
                                        .onChanged { value in
                                            isInteracting = true
                                            let nextZoom = min(maxZoom, max(minZoom, lastZoom * value))
                                            zoom = nextZoom
                                            offset = clampedOffset(offset, zoom: nextZoom, viewport: vp)
                                        }
                                        .onEnded { _ in
                                            lastZoom = zoom
                                            lastOffset = offset
                                            isInteracting = false
                                        }
                                )
                                .onAppear { viewportSize = vp }
                                .onChange(of: vp) { newSize in
                                    viewportSize = newSize
                                    offset = clampedOffset(offset, zoom: zoom, viewport: newSize)
                                    lastOffset = offset
                                }
                            }
                            .frame(width: 180, height: 180)
                            Spacer()
                        }
                        .padding(.vertical, 8)

                        HStack {
                            Text(L("Zoom"))
                            Slider(value: Binding(
                                get: { zoom },
                                set: { next in
                                    zoom = next
                                    lastZoom = next
                                    offset = clampedOffset(offset, zoom: next, viewport: viewportSize)
                                    lastOffset = offset
                                }
                            ), in: minZoom...maxZoom)
                            Text(String(format: "%.1f×", zoom))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 36, alignment: .trailing)
                        }

                        if zoom > 1.001 || offset != .zero {
                            Button(L("Reset Crop")) {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    zoom = 1.0; lastZoom = 1.0
                                    offset = .zero; lastOffset = .zero
                                }
                            }
                        }
                    }

                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label(normalized == nil ? L("Choose Icon Image") : L("Change Icon Image"),
                              systemImage: "photo.on.rectangle")
                    }
                } header: {
                    Text(L("Icon Image"))
                } footer: {
                    if normalized != nil {
                        Text(L("Drag to reposition and pinch to zoom."))
                    } else {
                        Text("从相册选一张图当作新图标。")
                    }
                }

                Section {
                    Text("点右上角「应用」一次完成：桌面上的替身图标会用新图标 + 新名称，原 App 自动移入 App 资源库。恢复桌面布局时替身一并移除。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L("New Custom Icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Apply")) {
                        guard let img = normalized, !rendering else { return }
                        rendering = true
                        let z = zoom, off = offset, vp = viewportSize
                        let bid = bundleID, name = title
                        Task {
                            let png = await Task.detached(priority: .userInitiated) {
                                Skins.cropAndRender(img, zoom: z, offset: off,
                                                    viewportSize: vp,
                                                    outputSize: CGSize(width: 256, height: 256))
                            }.value
                            rendering = false
                            if let png {
                                onApply(bid, name, png, true)
                                dismiss()
                            }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canApply)
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        let prep = await Task.detached(priority: .userInitiated) {
                            Skins.normalize(image, maxDimension: 1024)
                        }.value
                        normalized = prep
                        zoom = 1.0; lastZoom = 1.0
                        offset = .zero; lastOffset = .zero
                    }
                    pickerItem = nil
                }
            }
            .sheet(isPresented: $showAppPicker) {
                HomeScreenAppPickerSheet(apps: homeApps) { selected in
                    bundleID = selected.bundleID
                    let parts = selected.displayName.components(separatedBy: " · ")
                    let short = parts.last ?? selected.displayName
                    selectedAppName = short
                    title = short
                }
            }
        }
    }

    private func clampedOffset(_ proposed: CGSize, zoom: CGFloat, viewport: CGSize) -> CGSize {
        guard let img = normalized,
              img.size.width > 0, img.size.height > 0,
              viewport.width > 0, viewport.height > 0 else { return .zero }
        let base = max(viewport.width / img.size.width, viewport.height / img.size.height)
        let displayedW = img.size.width * base * zoom
        let displayedH = img.size.height * base * zoom
        let maxX = max(0, (displayedW - viewport.width) / 2)
        let maxY = max(0, (displayedH - viewport.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, proposed.width)),
            height: min(maxY, max(-maxY, proposed.height))
        )
    }
}

private struct HomeScreenAppPickerSheet: View {
    let apps: [HomeScreenApp]
    let onSelect: (HomeScreenApp) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [HomeScreenApp] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return apps }
        return apps.filter {
            $0.displayName.localizedCaseInsensitiveContains(q) ||
            $0.bundleID.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { app in
                Button {
                    onSelect(app)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.displayName).foregroundStyle(.primary)
                        Text(app.bundleID).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $query, prompt: L("Search apps or Bundle ID"))
            .navigationTitle(L("Home Screen Apps"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
    }
}
