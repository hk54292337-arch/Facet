// SPDX-License-Identifier: GPL-3.0-only
//
//  BatteryCheck.swift
//  Battery health read-out. iOS writes one Analytics-* log per day under
//  /private/var/mobile/Library/Logs/CrashReporter; they carry the gas gauge
//  telemetry (cycle count, FCC, Qmax, Ra table, UPOC, serial-changed flag).
//
//  Read-only: the parser opens files through a hotd0g sandbox extension
//  (hotd0g, Simon Münch / lostfnm, GPL-3.0) and never writes.
//  The parser itself is BattLab's PowerlogReader (huami1314/BattLab, GPL-3.0).
//

import Charts
import SwiftUI
import UIKit

@MainActor
final class BatteryCheckModel: ObservableObject {
    @Published var report: BatteryReport?
    @Published var errorMessage: String?
    @Published var logs: [String] = []
    @Published var loading = false

    func refresh() async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        let outcome = await Task.detached(priority: .userInitiated) {
            PowerlogReader.loadFromSystem()
        }.value
        report = outcome.report
        errorMessage = outcome.error
        logs = outcome.logs
        loading = false
    }

    func importLog(_ url: URL) async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        let outcome = await Task.detached(priority: .userInitiated) {
            PowerlogReader.loadFromImportedFile(url)
        }.value
        report = outcome.report
        errorMessage = outcome.error
        logs = outcome.logs
        loading = false
    }
}

struct BatteryCheckTool: View {
    @StateObject private var model = BatteryCheckModel()
    @State private var showImporter = false
    @State private var showRaw = false
    @State private var showLogs = false
    @State private var copiedAll = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if model.loading && model.report == nil {
                    BatteryCard {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在解析电池分析日志…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                }

                if let error = model.errorMessage, model.report == nil {
                    BatteryCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("未能读取电池数据", systemImage: "exclamationmark.triangle.fill")
                                .font(.headline)
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 10) {
                                Button("重试读取") {
                                    Task { await model.refresh() }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                Button("导入日志文件") {
                                    showImporter = true
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if let report = model.report {
                    coreCard(report)
                    authenticCard(report)
                    capacityCard(report)
                    trendCard(report)
                    resistanceCard(report)
                    rawCard(report)
                }

                noticeCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("电池体检")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await model.refresh() }
                } label: {
                    if model.loading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(model.loading)
            }
            if model.report != nil {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        copyAll()
                    } label: {
                        Image(systemName: copiedAll ? "checkmark" : "doc.on.doc")
                    }
                }
            }
        }
        .refreshable { await model.refresh() }
        .task {
            if model.report == nil { await model.refresh() }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.data, .item],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await model.importLog(url) }
            }
        }
    }

    // MARK: - 核心体检

    private func coreCard(_ r: BatteryReport) -> some View {
        let cols = [GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)]
        return BatteryCard {
            VStack(alignment: .leading, spacing: 12) {
                BatteryHeader(icon: "waveform.path.ecg", color: .green, title: "核心体检")
                LazyVGrid(columns: cols, spacing: 8) {
                    tile(value: r.actualRetentionPercent.map { String(format: "%.1f", $0) } ?? "--",
                         unit: "%", label: "真实容量保持",
                         note: "相对峰值", accent: healthColor(r.actualRetentionPercent))
                    tile(value: r.cycleCount.map(String.init) ?? "--",
                         unit: "次", label: "循环次数",
                         note: "累计充放电", accent: .primary)
                    tile(value: r.weightedRa.map(String.init) ?? "--",
                         unit: "mΩ", label: "电芯内阻",
                         note: raVerdict(r.weightedRa), accent: raColor(r.weightedRa))
                    tile(value: r.nominalCapacity.map(String.init) ?? "--",
                         unit: "mAh", label: "当前满充",
                         note: "实测 NCC", accent: .primary)
                    tile(value: r.maxFCC.map(String.init) ?? "--",
                         unit: "mAh", label: "历史峰值",
                         note: "≈出厂满充", accent: .primary)
                    tile(value: r.designCapacity.map(String.init) ?? "--",
                         unit: "mAh", label: "设计容量",
                         note: r.designInferred ? "由健康度反推" : "标称值", accent: .secondary)
                }
            }
        }
    }

    private func tile(value: String, unit: String, label: String, note: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(label).font(.caption2.weight(.medium)).lineLimit(1)
            Text(note).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .padding(8)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 验机

    private func authenticCard(_ r: BatteryReport) -> some View {
        BatteryCard {
            VStack(alignment: .leading, spacing: 10) {
                BatteryHeader(icon: "checkmark.shield", color: .teal, title: "整机核验")
                VStack(spacing: 0) {
                    row("电芯是否原装", serialText(r),
                        note: r.batterySerialChanged == nil ? "日志未记录该字段" : "BatterySerialChanged", last: false)
                    row("意外关机次数", r.lifetimeUPOCount.map { "\($0) 次" } ?? "--",
                        note: "LifetimeUPOCount")
                    row("安全事件计数", safetyText(r),
                        note: r.safetyEventCount > 0 ? "已检查 \(r.safetyEventCount) 项" : "无记录")
                    row("电芯制造批次", r.manufactureWeekText ?? "--",
                        note: "WeekMfd \(r.weekMfd ?? 0)", last: true)
                }
            }
        }
    }

    private func serialText(_ r: BatteryReport) -> String {
        guard let changed = r.batterySerialChanged else { return "--" }
        return changed == 0 ? "原装（未更换）" : "已更换 / 非原装"
    }

    private func safetyText(_ r: BatteryReport) -> String {
        guard r.safetyEventCount > 0 else { return "--" }
        return r.safetyEventTotal == 0 ? "0（正常）" : "\(r.safetyEventTotal)"
    }

    // MARK: - 容量明细

    private func capacityCard(_ r: BatteryReport) -> some View {
        BatteryCard {
            VStack(alignment: .leading, spacing: 10) {
                BatteryHeader(icon: "battery.100", color: .blue, title: "容量与 Qmax")
                VStack(spacing: 0) {
                    row("系统显示健康度",
                        r.systemHealthPercent.map { String(format: "%.0f%%", $0) } ?? "--",
                        note: "设置里封顶 100%")
                    row("当前满充容量", r.nominalCapacity.map { "\($0) mAh" } ?? "--",
                        note: "NominalChargeCapacity")
                    row("原始最大容量", r.rawMaxCapacity.map { "\($0) mAh" } ?? "--",
                        note: "AppleRawMaxCapacity")
                    row("满充区间 FCC", fccRange(r), note: "Minimum / MaximumFCC")
                    row("Qmax 化学容量", r.qmaxCell0.map { "\($0) mAh" } ?? "--",
                        note: qmaxRange(r))
                    row("上次 Qmax 校准", r.cycleCountLastQmax.map { "第 \($0) 次循环" } ?? "--",
                        note: "CycleCountLastQmax", last: true)
                }
            }
        }
    }

    // MARK: - 趋势

    @ViewBuilder
    private func trendCard(_ r: BatteryReport) -> some View {
        let caps = r.samples.filter { $0.nominalMah != nil }
        let socs = r.samples.filter { $0.dailyMinSoc != nil && $0.dailyMaxSoc != nil }
        BatteryCard {
            VStack(alignment: .leading, spacing: 10) {
                BatteryHeader(icon: "chart.xyaxis.line", color: .indigo, title: "历史趋势")
                if caps.count >= 2 {
                    Text("满充容量（mAh）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Chart(caps) { sample in
                        LineMark(x: .value("日期", sample.date),
                                 y: .value("满充", sample.nominalMah ?? 0))
                            .foregroundStyle(.blue)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("日期", sample.date),
                                  y: .value("满充", sample.nominalMah ?? 0))
                            .foregroundStyle(.blue)
                            .symbolSize(24)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 140)
                }
                if socs.count >= 2 {
                    Text("每日电量区间（%）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    Chart(socs) { sample in
                        BarMark(x: .value("日期", sample.date, unit: .day),
                                yStart: .value("最低", sample.dailyMinSoc ?? 0),
                                yEnd: .value("最高", sample.dailyMaxSoc ?? 0),
                                width: .fixed(9))
                            .foregroundStyle(.teal)
                            .cornerRadius(3)
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 120)
                }
                if caps.count < 2 && socs.count < 2 {
                    Text("目前只解析到 1 天记录，曲线需要至少 2 天。系统每天会自动生成一份分析日志，过几天再看就有了。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let first = r.samples.first?.date, let last = r.samples.last?.date {
                    Text("共 \(r.samples.count) 天记录 · \(Self.dayFormatter.string(from: first)) 至 \(Self.dayFormatter.string(from: last))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 内阻分布

    @ViewBuilder
    private func resistanceCard(_ r: BatteryReport) -> some View {
        if !r.raTable.isEmpty {
            let charted = r.raTable.filter { $0.id <= 13 }
            BatteryCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        BatteryHeader(icon: "chart.bar.xaxis", color: .orange, title: "内阻分布")
                        Spacer()
                        if let ra = r.weightedRa {
                            Text("加权 \(ra) mΩ")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(raColor(ra))
                        }
                    }
                    Chart(charted) { point in
                        BarMark(x: .value("档位", "R\(point.id)"),
                                y: .value("内阻", point.resistanceMOhm),
                                width: .fixed(11))
                            .foregroundStyle(.orange)
                            .cornerRadius(2)
                    }
                    .frame(height: 130)
                    Text("R1–R13 是不同电量区间的电芯内阻，越低越健康。R14/R15 位于放电截止点，阻值天然偏高，未计入。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 全部字段

    private func rawCard(_ r: BatteryReport) -> some View {
        BatteryCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("全部底层字段（\(r.rawTelemetry.count) 项）")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Button {
                        copyAll()
                    } label: {
                        Label(copiedAll ? "已复制" : "一键复制",
                              systemImage: copiedAll ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                DisclosureGroup(showRaw ? "收起字段列表" : "展开查看", isExpanded: $showRaw) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(r.rawTelemetry) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.key)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 8)
                                Text(item.value)
                                    .font(.caption.bold().monospacedDigit())
                            }
                            Divider()
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.footnote)
            }
        }
    }

    // MARK: - 只读说明

    private var noticeCard: some View {
        BatteryCard {
            DisclosureGroup("数据来源与诊断", isExpanded: $showLogs) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("数据来自系统每天生成的本地分析日志（Analytics-*），只读不写，不会改动任何系统文件。若一直读不到，请到「设置 → 隐私与安全性 → 分析与改进」打开「共享 iPhone 分析」，隔一天再来看；也可以用「导入日志文件」手动选择。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.logs.joined(separator: "\n"))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .padding(.top, 6)
            }
            .font(.subheadline.weight(.medium))
        }
    }

    // MARK: - 复制

    private func copyAll() {
        guard let text = fullText() else { return }
        UIPasteboard.general.string = text
        copiedAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedAll = false }
    }

    private func fullText() -> String? {
        guard let r = model.report else { return nil }
        var lines: [String] = []
        lines.append("【电池体检报告】")
        lines.append("设备：\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)")
        lines.append("数据源：\(r.sourceName)（最近 \(r.daysCount) 天）")
        lines.append("")
        lines.append("真实容量保持：\(r.actualRetentionPercent.map { String(format: "%.1f%%", $0) } ?? "--")")
        lines.append("循环次数：\(r.cycleCount.map { "\($0) 次" } ?? "--")")
        lines.append("电芯内阻：\(r.weightedRa.map { "\($0) mΩ（\(raVerdict(r.weightedRa))）" } ?? "--")")
        lines.append("当前满充容量：\(r.nominalCapacity.map { "\($0) mAh" } ?? "--")")
        lines.append("历史峰值容量：\(r.maxFCC.map { "\($0) mAh" } ?? "--")")
        lines.append("设计容量：\(r.designCapacity.map { "\($0) mAh\(r.designInferred ? "（反推）" : "")" } ?? "--")")
        lines.append("系统健康度：\(r.systemHealthPercent.map { String(format: "%.0f%%", $0) } ?? "--")")
        lines.append("Qmax：\(r.qmaxCell0.map { "\($0) mAh" } ?? "--")\(qmaxRange(r).map { "（\($0)）" } ?? "")")
        lines.append("FCC 区间：\(fccRange(r))")
        lines.append("电芯原装：\(serialText(r))")
        lines.append("意外关机次数：\(r.lifetimeUPOCount.map { "\($0) 次" } ?? "--")")
        lines.append("安全事件：\(safetyText(r))")
        lines.append("制造批次：\(r.manufactureWeekText ?? "--")")
        lines.append("")
        lines.append("— 全部底层字段 —")
        for item in r.rawTelemetry {
            lines.append("\(item.key) = \(item.value)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 取值与判级

    private func row(_ label: String, _ value: String, note: String? = nil, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.subheadline)
                    if let note, !note.isEmpty {
                        Text(note).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 10)
                Text(value)
                    .font(.subheadline.bold().monospacedDigit())
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 8)
            if !last { Divider() }
        }
    }

    private func healthColor(_ pct: Double?) -> Color {
        guard let p = pct else { return .primary }
        if p >= 90 { return .green }
        if p >= 80 { return .yellow }
        return .orange
    }

    private func raColor(_ ra: Int?) -> Color {
        guard let v = ra else { return .primary }
        if v <= 50 { return .green }
        if v <= 85 { return .yellow }
        return .orange
    }

    private func raVerdict(_ ra: Int?) -> String {
        guard let v = ra else { return "—" }
        if v <= 50 { return "极佳" }
        if v <= 85 { return "良好" }
        if v <= 120 { return "一般" }
        return "偏高"
    }

    private func fccRange(_ r: BatteryReport) -> String {
        guard let lo = r.minFCC, let hi = r.maxFCC else { return "--" }
        return "\(lo) – \(hi) mAh"
    }

    private func qmaxRange(_ r: BatteryReport) -> String? {
        guard let lo = r.minQmax, let hi = r.maxQmax else { return nil }
        return "区间 \(lo) – \(hi) mAh"
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}

private struct BatteryCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .systemBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct BatteryHeader: View {
    let icon: String
    let color: Color
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title).font(.headline)
        }
    }
}
