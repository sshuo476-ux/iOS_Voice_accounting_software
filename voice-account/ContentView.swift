//
//  ContentView.swift
//  voice-account
//
//  Created by songshuo on 2026/4/24.
//

import SwiftUI
import Combine
import AVFoundation

struct ContentView: View {
    @StateObject private var store = LedgerStore()

    var body: some View {
        TabView {
            HomePage()
                .environmentObject(store)
                .tabItem {
                    Label("记账", systemImage: "mic.fill")
                }

            StatsPage()
                .environmentObject(store)
                .tabItem {
                    Label("统计", systemImage: "chart.bar.fill")
                }

            HistoryPage()
                .environmentObject(store)
                .tabItem {
                    Label("历史", systemImage: "clock.arrow.circlepath")
                }

            SettingsPage()
                .environmentObject(store)
                .tabItem {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
        }
        .tint(Theme.accentStrong)
    }
}

// MARK: - Pages

private struct HomePage: View {
    @EnvironmentObject private var store: LedgerStore
    @StateObject private var recorder = VoiceRecorderService()
    @State private var showingManualEntry = false
    @State private var voiceDrafts: [VoiceEntryDraft] = []
    @State private var toast: String?

    private var voiceText: String {
        if recorder.isAnalyzing {
            return "AI 正在识别音频里的金额、标题和分类..."
        }
        if recorder.isUploading {
            return "录音已结束，正在保存音频..."
        }
        if recorder.isRecording {
            return "正在录音... 再次点击结束并交给 AI 解析。"
        }
        return "点击录音按钮，说出“午餐 42 元 餐饮”，结束后会自动解析成账目。"
    }

    private var isVoiceBusy: Bool {
        recorder.isUploading || recorder.isAnalyzing
    }

    var body: some View {
        LedgerScreen {
            HeaderBlock(label: "Voice Ledger", title: "记账", subtitle: store.todayLabel) {
                Chip(systemImage: "waveform.path.ecg", text: "语音优先")
            }

            HeroCard(
                label: "本月支出",
                value: store.formatCurrency(store.monthTotal),
                note: "连续 7 天有记账，习惯保持得很好。",
                metaLabel: "今日笔数",
                metaValue: "\(store.todayEntries.count)",
                variant: .ledger
            )

            HStack(spacing: 12) {
                Button {
                    Task {
                        if recorder.isRecording {
                            do {
                                voiceDrafts = try await recorder.stopUploadAndParse(categories: store.categories)
                                showToast(voiceDrafts.isEmpty ? "没有识别到账目" : "AI 已完成解析")
                            } catch {
                                showToast(error.localizedDescription)
                            }
                        } else {
                            do {
                                try await recorder.start()
                                showToast("开始录音")
                            } catch {
                                showToast(error.localizedDescription)
                            }
                        }
                    }
                } label: {
                    ActionCard(
                        icon: recorder.isRecording ? "stop.fill" : "mic.fill",
                        badge: recorder.statusBadge,
                        title: "语音输入",
                        text: voiceText,
                        tint: recorder.isRecording ? Theme.danger : (recorder.isAnalyzing ? Theme.green : Theme.accentStrong)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isVoiceBusy)
                .scaleEffect(recorder.isRecording ? 1.015 : 1)

                Button {
                    showingManualEntry = true
                } label: {
                    ActionCard(
                        icon: "square.and.pencil",
                        badge: "弹出录入",
                        title: "手动输入",
                        text: "填写金额、标题、时间与分类，适合补记或精细整理。",
                        tint: Theme.brown
                    )
                }
                .buttonStyle(.plain)
            }

            if isVoiceBusy {
                AIParsingPanel(isUploading: recorder.isUploading)
            }

            if !voiceDrafts.isEmpty {
                VoiceDraftPanel(drafts: $voiceDrafts, categories: store.categories) {
                    saveVoiceDrafts()
                } discard: {
                    voiceDrafts = []
                    showToast("已取消 AI 解析结果")
                }
            }

            SectionTitle(label: "Today", title: "今日记录") {
                Chip(systemImage: "receipt.fill", text: "\(store.todayEntries.count) 条记录")
            }

            VStack(spacing: 0) {
                if store.todayEntries.isEmpty {
                    EmptyBlock(icon: "sparkles", title: "今天还没有记录", text: "试试长按语音输入，或点击右侧按钮手动补记。")
                } else {
                    ForEach(store.todayEntries) { entry in
                        EntryRow(entry: entry, category: store.category(for: entry.categoryID), showsSource: true)
                        Divider().overlay(Theme.line)
                    }
                }
            }
            .cardStyle()
        }
        .sheet(isPresented: $showingManualEntry) {
            ManualEntrySheet()
                .environmentObject(store)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .toast(message: $toast)
    }

    private func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == message { toast = nil }
        }
    }

    private func saveVoiceDrafts() {
        let validDrafts = voiceDrafts.filter {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (Double($0.amountText) ?? 0) > 0
        }
        for draft in validDrafts {
            store.addEntry(
                title: draft.title,
                amount: Double(draft.amountText) ?? 0,
                time: draft.time,
                categoryID: draft.categoryID,
                source: .voice
            )
        }
        voiceDrafts = []
        showToast("已保存 \(validDrafts.count) 条语音账目")
    }
}

private struct StatsPage: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var period: StatsPeriod = .month

    private var stats: LedgerStats {
        store.stats(for: period)
    }

    var body: some View {
        LedgerScreen {
            HeaderBlock(label: "Analytics", title: "统计", subtitle: "快速切换月 / 季度 / 年，观察花销趋势与分类结构。") {
                Chip(systemImage: "chart.pie.fill", text: "智能概览")
            }

            HeroCard(
                label: "当前周期支出",
                value: store.formatCurrency(stats.total),
                note: "\(period.summaryLabel)共 \(stats.count) 笔支出，重点关注异常抬升的时间段。",
                metaLabel: "单笔均值",
                metaValue: store.formatCurrency(stats.average),
                variant: .stats
            )

            Picker("", selection: $period) {
                ForEach(StatsPeriod.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(6)
            .background(Theme.muted.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .cardStyle()

            ChartPanel(label: "Trend", title: "趋势图", chip: period == .month ? "按日期展开" : "按月份聚合") {
                if stats.trend.isEmpty {
                    EmptyBlock(icon: "chart.line.uptrend.xyaxis", title: "当前周期暂无支出数据", text: "去记账页新增一条记录后，这里会自动更新。")
                } else {
                    TrendChart(values: stats.trend, currency: store.formatCurrency)
                }
            }

            ChartPanel(label: "Distribution", title: "分布图", chip: "从高到低") {
                if stats.distribution.isEmpty {
                    EmptyBlock(icon: "chart.pie", title: "暂无分类分布数据", text: "新增记录后会显示分类占比。")
                } else {
                    DistributionChart(values: stats.distribution, currency: store.formatCurrency)
                }
            }
        }
    }
}

private struct HistoryPage: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var filter: HistoryFilter = .all

    private var groups: [HistoryGroup] {
        store.historyGroups.filter { filter.contains($0.date) }
    }

    var body: some View {
        LedgerScreen {
            HeaderBlock(label: "Timeline", title: "历史", subtitle: "按天查看记账明细，适合快速回溯与对账。") {
                Chip(systemImage: "calendar", text: "按日聚合")
            }

            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text("History Summary")
                        .sectionLabel()
                    Text(store.formatCurrency(groups.reduce(0) { $0 + $1.total }))
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                    Text("已为你整理 \(groups.reduce(0) { $0 + $1.items.count }) 条历史记录。")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }

                Spacer()

                VStack(spacing: 4) {
                    Text("分组")
                        .sectionLabel()
                    Text("\(groups.count)")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .glassStyle()

            Picker("", selection: $filter) {
                ForEach(HistoryFilter.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(6)
            .background(Theme.muted.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .cardStyle()

            if groups.isEmpty {
                EmptyBlock(icon: "shippingbox", title: "这个时间范围内还没有历史记录", text: "你可以先去记账页新增一条记录。")
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.dateLabel)
                                    .font(.system(size: 18, weight: .semibold))
                                Text("\(group.items.count) 条记录")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Text(store.formatCurrency(group.total))
                                .font(.headline)
                        }

                        VStack(spacing: 0) {
                            ForEach(group.items) { entry in
                                EntryRow(entry: entry, category: store.category(for: entry.categoryID), showsSource: false)
                                if entry.id != group.items.last?.id {
                                    Divider().overlay(Theme.line)
                                }
                            }
                        }
                    }
                    .cardStyle()
                }
            }
        }
    }
}

private struct SettingsPage: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var showingCategorySheet = false
    @State private var editingCategory: LedgerCategory?
    @State private var toast: String?

    var body: some View {
        LedgerScreen {
            HStack(spacing: 14) {
                ZStack {
                    LinearGradient(colors: [Theme.gold, Theme.accent, Theme.green], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "person.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Account")
                        .sectionLabel()
                    Text("设置")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                    Text("管理货币单位、分类体系与账本数据导出。")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassStyle()

            SettingsPanel(label: "Currency", title: "货币单位") {
                Chip(systemImage: "banknote.fill", text: store.currency.label)
            } content: {
                Picker("", selection: $store.currency) {
                    ForEach(CurrencyKind.allCases) { currency in
                        Text(currency.label).tag(currency)
                    }
                }
                .pickerStyle(.segmented)
                .padding(6)
                .background(Theme.muted.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            SettingsPanel(label: "Categories", title: "分类管理") {
                Button {
                    editingCategory = nil
                    showingCategorySheet = true
                } label: {
                    Label("新增", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(SecondaryButtonStyle())
            } content: {
                VStack(spacing: 8) {
                    ForEach(store.categories) { category in
                        CategoryRow(category: category) {
                            editingCategory = category
                            showingCategorySheet = true
                        } delete: {
                            do {
                                try store.deleteCategory(category)
                                showToast("分类已删除")
                            } catch {
                                showToast(error.localizedDescription)
                            }
                        }
                    }
                }
            }

            SettingsPanel(label: "Data", title: "数据管理") {
                Chip(systemImage: "externaldrive.fill", text: "\(store.entries.count) 条记录")
            } content: {
                VStack(spacing: 12) {
                    Button {
                        showToast("CSV 导出已准备")
                    } label: {
                        Label("导出 CSV 数据", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button(role: .destructive) {
                        store.clearEntries()
                        showToast("数据已清空")
                    } label: {
                        Label("清空所有数据", systemImage: "trash.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DangerButtonStyle())
                }
            }
        }
        .sheet(isPresented: $showingCategorySheet) {
            CategorySheet(category: editingCategory)
                .environmentObject(store)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .toast(message: $toast)
    }

    private func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == message { toast = nil }
        }
    }
}

// MARK: - Shared UI

private struct LedgerScreen<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    content
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 96)
            }
        }
    }
}

private struct HeaderBlock<Trailing: View>: View {
    let label: String
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(label).sectionLabel()
                Text(title)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .tracking(-0.7)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)
            trailing
        }
    }
}

private struct SectionTitle<Trailing: View>: View {
    let label: String
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(label).sectionLabel()
                Text(title)
                    .font(.system(size: 25, weight: .semibold, design: .rounded))
            }
            Spacer()
            trailing
        }
        .padding(.top, 4)
    }
}

private struct HeroCard: View {
    enum Variant {
        case ledger
        case stats
    }

    let label: String
    let value: String
    let note: String
    let metaLabel: String
    let metaValue: String
    let variant: Variant

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: variant == .ledger
                    ? [Color(red: 0.19, green: 0.13, blue: 0.08), Theme.accent.opacity(0.72), Theme.gold.opacity(0.45)]
                    : [Color(red: 0.16, green: 0.11, blue: 0.07), Theme.green.opacity(0.82), Theme.accent.opacity(0.42)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(.white.opacity(0.12))
                .frame(width: 160, height: 160)
                .offset(x: 210, y: -55)

            Circle()
                .fill(.white.opacity(0.08))
                .frame(width: 120, height: 120)
                .offset(x: -36, y: 110)

            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(label)
                        .font(.caption.weight(.bold))
                        .tracking(2.6)
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.76))
                    Text(value)
                        .font(.system(size: 38, weight: .semibold, design: .rounded))
                        .tracking(-1)
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.75)
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 5) {
                    Text(metaLabel)
                        .font(.caption2.weight(.bold))
                        .tracking(1.8)
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.68))
                    Text(metaValue)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(20)
        }
        .frame(minHeight: 174)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Color(red: 0.29, green: 0.18, blue: 0.09).opacity(0.14), radius: 28, x: 0, y: 18)
    }
}

private struct ActionCard: View {
    let icon: String
    let badge: String
    let title: String
    let text: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 48, height: 48)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Spacer()
                Text(badge)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.58), in: Capsule())
            }

            Text(title)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .lineLimit(3)
                .frame(minHeight: 58, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassStyle()
    }
}

private struct Chip: View {
    let systemImage: String?
    let text: String

    init(systemImage: String? = nil, text: String) {
        self.systemImage = systemImage
        self.text = text
    }

    var body: some View {
        HStack(spacing: 7) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(Theme.accent)
            }
            Text(text)
                .lineLimit(1)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(0.68), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.88), lineWidth: 1))
    }
}

private struct EntryRow: View {
    let entry: LedgerEntry
    let category: LedgerCategory
    let showsSource: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: category.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(category.color)
                .frame(width: 46, height: 46)
                .background(category.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 17, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Circle()
                        .fill(category.color)
                        .frame(width: 7, height: 7)
                }
                Text(rowMeta)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }

            Spacer()

            Text(entry.formattedAmount)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var rowMeta: String {
        let time = entry.time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        if showsSource {
            return "\(category.name) · \(time) · \(entry.source.title)"
        }
        return "\(category.name) · \(time)"
    }
}

private struct EmptyBlock: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.accent)
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}

private struct AIParsingPanel: View {
    let isUploading: Bool
    @State private var isAnimating = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(Theme.green.opacity(0.18), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: 0.72)
                    .stroke(Theme.green, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(isAnimating ? 360 : 0))
                    .animation(.linear(duration: 1.1).repeatForever(autoreverses: false), value: isAnimating)
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.green)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 6) {
                Text(isUploading ? "正在保存录音" : "AI 正在解析账目")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text(isUploading ? "音频会先保存为 .m4a，再交给模型识别。" : "正在提取金额、标题与最合适的分类。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }

            Spacer()
        }
        .padding(16)
        .background(LinearGradient(colors: [Theme.green.opacity(0.13), Theme.cardSolid], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.green.opacity(0.18), lineWidth: 1))
        .onAppear { isAnimating = true }
    }
}

private struct VoiceDraftPanel: View {
    @Binding var drafts: [VoiceEntryDraft]
    let categories: [LedgerCategory]
    let save: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(label: "AI Result", title: "待确认账目") {
                Chip(systemImage: "wand.and.stars", text: "\(drafts.count) 条")
            }

            ForEach($drafts) { $draft in
                VoiceDraftRow(draft: $draft, categories: categories)
            }

            HStack(spacing: 10) {
                Button(action: discard) {
                    Label("取消", systemImage: "xmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(action: save) {
                    Label("统一保存", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .cardStyle()
    }
}

private struct VoiceDraftRow: View {
    @Binding var draft: VoiceEntryDraft
    let categories: [LedgerCategory]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                TextField("标题", text: $draft.title)
                    .textFieldStyle(.roundedBorder)
                TextField("金额", text: $draft.amountText)
                    .textFieldStyle(.roundedBorder)
#if os(iOS)
                    .keyboardType(.decimalPad)
#endif
                    .frame(width: 96)
            }

            HStack(spacing: 10) {
                Picker("分类", selection: $draft.categoryID) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)

                DatePicker("", selection: $draft.time, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            }
        }
        .padding(12)
        .background(.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

private struct ChartPanel<Content: View>: View {
    let label: String
    let title: String
    let chip: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(label: label, title: title) {
                Chip(text: chip)
            }
            content
        }
        .cardStyle()
    }
}

private struct TrendChart: View {
    let values: [(String, Double)]
    let currency: (Double) -> String

    private var maxValue: Double {
        max(values.map(\.1).max() ?? 1, 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(values, id: \.0) { label, value in
                VStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.accent.opacity(0.45), Theme.accentStrong], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(CGFloat(value / maxValue) * 160, 18))
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text(currency(value))
                        .font(.system(size: 9, weight: .regular))
                        .foregroundStyle(Theme.muted)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minHeight: 214, alignment: .bottom)
    }
}

private struct DistributionChart: View {
    let values: [CategoryTotal]
    let currency: (Double) -> String

    private var maxValue: Double {
        max(values.map(\.total).max() ?? 1, 1)
    }

    var body: some View {
        VStack(spacing: 14) {
            ForEach(values) { item in
                VStack(spacing: 8) {
                    HStack {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(item.color)
                                .frame(width: 8, height: 8)
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        Text(currency(item.total))
                            .font(.subheadline.weight(.semibold))
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.line.opacity(0.7))
                            Capsule()
                                .fill(item.color)
                                .frame(width: proxy.size.width * CGFloat(item.total / maxValue))
                        }
                    }
                    .frame(height: 12)
                }
            }
        }
    }
}

private struct SettingsPanel<Trailing: View, Content: View>: View {
    let label: String
    let title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(label: label, title: title) {
                trailing
            }
            content
        }
        .cardStyle()
    }
}

private struct CategoryRow: View {
    let category: LedgerCategory
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: category.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(category.color)
                .frame(width: 44, height: 44)
                .background(category.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(category.name)
                    .font(.subheadline.weight(.semibold))
                Text(category.hex)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }

            Spacer()

            Button("编辑", action: edit)
                .buttonStyle(SecondaryButtonStyle(compact: true))
            Button("删除", action: delete)
                .buttonStyle(DangerButtonStyle(compact: true))
        }
        .padding(12)
        .background(Theme.cardSolid, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

// MARK: - Sheets

private struct ManualEntrySheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var title = ""
    @State private var time = Date()
    @State private var categoryID = "food"

    var body: some View {
        NavigationStack {
            Form {
                TextField("金额", text: $amount)
#if os(iOS)
                    .keyboardType(.decimalPad)
#endif
                TextField("标题", text: $title)
                DatePicker("时间", selection: $time)
                Picker("分类", selection: $categoryID) {
                    ForEach(store.categories) { category in
                        Text(category.name).tag(category.id)
                    }
                }
            }
            .navigationTitle("手动记一笔")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存记录") {
                        store.addEntry(title: title, amount: Double(amount) ?? 0, time: time, categoryID: categoryID, source: .manual)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (Double(amount) ?? 0) <= 0)
                }
            }
            .onAppear {
                categoryID = store.categories.first?.id ?? "food"
            }
        }
    }
}

private struct CategorySheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    let category: LedgerCategory?
    @State private var name = ""
    @State private var symbol = "tag.fill"
    @State private var colorName = "accent"

    private let symbols = [
        ("fork.knife", "餐饮"),
        ("car.fill", "交通"),
        ("bag.fill", "购物"),
        ("film.fill", "娱乐"),
        ("heart.fill", "健康"),
        ("tag.fill", "通用")
    ]

    private let colors = [
        ("accent", "陶橙"),
        ("green", "松绿"),
        ("gold", "金色"),
        ("brown", "棕色"),
        ("purple", "紫色"),
        ("rose", "玫红")
    ]

    var body: some View {
        NavigationStack {
            Form {
                TextField("分类名称", text: $name)
                Picker("图标", selection: $symbol) {
                    ForEach(symbols, id: \.0) { item in
                        Label(item.1, systemImage: item.0).tag(item.0)
                    }
                }
                Picker("色值", selection: $colorName) {
                    ForEach(colors, id: \.0) { item in
                        Text(item.1).tag(item.0)
                    }
                }
            }
            .navigationTitle(category == nil ? "新增分类" : "编辑分类")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存分类") {
                        store.saveCategory(id: category?.id, name: name, symbol: symbol, colorName: colorName)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                guard let category else { return }
                name = category.name
                symbol = category.symbol
                colorName = category.colorName
            }
        }
    }
}

// MARK: - Styles

private struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(Theme.cardSolid, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Theme.line, lineWidth: 1))
            .shadow(color: Color(red: 0.29, green: 0.18, blue: 0.09).opacity(0.08), radius: 24, x: 0, y: 10)
    }
}

private struct GlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(
                LinearGradient(colors: [.white.opacity(0.86), Theme.cardSolid.opacity(0.78)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(.white.opacity(0.72), lineWidth: 1))
            .shadow(color: Color(red: 0.29, green: 0.18, blue: 0.09).opacity(0.14), radius: 28, x: 0, y: 18)
    }
}

private extension View {
    func cardStyle() -> some View {
        modifier(CardModifier())
    }

    func glassStyle() -> some View {
        modifier(GlassModifier())
    }

    func sectionLabel() -> some View {
        self
            .font(.caption.weight(.bold))
            .tracking(1.4)
            .textCase(.uppercase)
            .foregroundStyle(Theme.muted)
    }

    func toast(message: Binding<String?>) -> some View {
        overlay(alignment: .top) {
            if let value = message.wrappedValue {
                Text(value)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Theme.ink.opacity(0.92), in: Capsule())
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.22), value: message.wrappedValue)
    }
}

private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(LinearGradient(colors: [Theme.accent, Theme.accentStrong], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Theme.accentStrong.opacity(0.25), radius: 18, x: 0, y: 12)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct SecondaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font((compact ? Font.caption : Font.body).weight(.bold))
            .foregroundStyle(Theme.accentStrong)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 9 : 14)
            .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct DangerButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font((compact ? Font.caption : Font.body).weight(.bold))
            .foregroundStyle(Theme.danger)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 9 : 14)
            .background(Theme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

// MARK: - Audio

@MainActor
private final class VoiceRecorderService: ObservableObject {
    @Published var isRecording = false
    @Published var isUploading = false
    @Published var isAnalyzing = false

    private let uploadURL = URL(string: "http://127.0.0.1:5000/upload-audio")!
    private let parseURL = URL(string: "http://127.0.0.1:5000/audio/parse")!
    private var recorder: AVAudioRecorder?
    private var currentFileURL: URL?

    var statusBadge: String {
        if isUploading { return "保存中" }
        if isAnalyzing { return "AI解析" }
        if isRecording { return "点击结束" }
        return "点击开始"
    }

    func start() async throws {
        guard !isRecording else { return }
        guard try await requestMicrophonePermission() else {
            throw VoiceRecorderError.microphoneDenied
        }

#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
#endif

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("voice-\(UUID().uuidString)")
            .appendingPathExtension("m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        let audioRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
        audioRecorder.prepareToRecord()
        audioRecorder.record()

        recorder = audioRecorder
        currentFileURL = fileURL
        isRecording = true
    }

    func stopUploadAndParse(categories: [LedgerCategory]) async throws -> [VoiceEntryDraft] {
        guard let fileURL = currentFileURL else {
            throw VoiceRecorderError.noRecording
        }

        recorder?.stop()
        recorder = nil
        isRecording = false

#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        try? AVAudioSession.sharedInstance().setActive(false)
#endif

        isUploading = true
        let remoteURL: URL
        do {
            remoteURL = try await upload(fileURL: fileURL)
        } catch {
            isUploading = false
            throw error
        }
        isUploading = false
        try? FileManager.default.removeItem(at: fileURL)
        currentFileURL = nil

        isAnalyzing = true
        defer { isAnalyzing = false }
        let parsedItems = try await parse(audioURL: remoteURL, categories: categories)
        return parsedItems.map { VoiceEntryDraft(parsedItem: $0, categories: categories) }
    }

    private func requestMicrophonePermission() async throws -> Bool {
#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        return await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
#else
        return await AVCaptureDevice.requestAccess(for: .audio)
#endif
    }

    private func upload(fileURL: URL) async throws -> URL {
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: uploadURL)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = try multipartBody(fileURL: fileURL, boundary: boundary)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw VoiceRecorderError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw VoiceRecorderError.uploadFailed(message)
        }

        let result = try JSONDecoder().decode(AudioUploadResponse.self, from: data)
        guard let url = URL(string: result.url) else {
            throw VoiceRecorderError.invalidResponse
        }
        return url
    }

    private func parse(audioURL: URL, categories: [LedgerCategory]) async throws -> [ParsedLedgerItem] {
        var request = URLRequest(url: parseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = AudioParseRequest(
            audioURL: audioURL.absoluteString,
            categories: categories.map { CategoryPayload(id: $0.id, name: $0.name) }
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw VoiceRecorderError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw VoiceRecorderError.parseFailed(message)
        }

        return try JSONDecoder().decode(AudioParseResponse.self, from: data).items
    }

    private func multipartBody(fileURL: URL, boundary: String) throws -> Data {
        var body = Data()
        let lineBreak = "\r\n"
        let filename = fileURL.lastPathComponent

        body.append("--\(boundary)\(lineBreak)")
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\(lineBreak)")
        body.append("Content-Type: audio/mp4\(lineBreak + lineBreak)")
        body.append(try Data(contentsOf: fileURL))
        body.append(lineBreak)
        body.append("--\(boundary)--\(lineBreak)")
        return body
    }
}

private struct AudioUploadResponse: Decodable {
    let url: String
}

private struct AudioParseRequest: Encodable {
    let audioURL: String
    let categories: [CategoryPayload]

    enum CodingKeys: String, CodingKey {
        case audioURL = "audio_url"
        case categories
    }
}

private struct CategoryPayload: Encodable {
    let id: String
    let name: String
}

private struct AudioParseResponse: Decodable {
    let items: [ParsedLedgerItem]
}

private struct ParsedLedgerItem: Decodable {
    let amount: Double
    let title: String
    let categoryID: String

    enum CodingKeys: String, CodingKey {
        case amount
        case title
        case categoryID = "category_id"
    }
}

private struct VoiceEntryDraft: Identifiable {
    let id = UUID()
    var title: String
    var amountText: String
    var categoryID: String
    var time = Date()

    init(parsedItem: ParsedLedgerItem, categories: [LedgerCategory]) {
        title = parsedItem.title
        amountText = String(format: "%.2f", parsedItem.amount)
        let categoryIDs = Set(categories.map(\.id))
        categoryID = categoryIDs.contains(parsedItem.categoryID) ? parsedItem.categoryID : (categories.first?.id ?? "food")
    }
}

private enum VoiceRecorderError: LocalizedError {
    case microphoneDenied
    case noRecording
    case invalidResponse
    case uploadFailed(String)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "请在系统设置中允许麦克风权限"
        case .noRecording:
            return "没有可上传的录音文件"
        case .invalidResponse:
            return "后端返回的数据格式不正确"
        case .uploadFailed(let message):
            return "录音上传失败：\(message)"
        case .parseFailed(let message):
            return "AI 解析失败：\(message)"
        }
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}

// MARK: - Data

private final class LedgerStore: ObservableObject {
    @Published var currency: CurrencyKind = .cny
    @Published var categories: [LedgerCategory] = LedgerCategory.defaults
    @Published var entries: [LedgerEntry] = LedgerEntry.defaults

    var todayEntries: [LedgerEntry] {
        entries
            .filter { Calendar.current.isDateInToday($0.time) }
            .sorted { $0.time > $1.time }
    }

    var monthTotal: Double {
        entries
            .filter { Calendar.current.isDate($0.time, equalTo: Date(), toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }
    }

    var historyGroups: [HistoryGroup] {
        let grouped = Dictionary(grouping: entries) { entry in
            Calendar.current.startOfDay(for: entry.time)
        }

        return grouped
            .map { date, items in
                HistoryGroup(date: date, items: items.sorted { $0.time > $1.time })
            }
            .sorted { $0.date > $1.date }
    }

    var todayLabel: String {
        Date().formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month(.wide).day().weekday(.wide))
    }

    func category(for id: String) -> LedgerCategory {
        categories.first { $0.id == id } ?? LedgerCategory.uncategorized
    }

    func formatCurrency(_ amount: Double) -> String {
        "\(currency.symbol)\(String(format: "%.2f", amount))"
    }

    func addVoiceEntry() {
        let presets = [
            ("冰美式", 22.0, "food"),
            ("便利店补货", 34.0, "groceries"),
            ("打车回家", 41.0, "transport"),
            ("晚餐简餐", 39.0, "food")
        ]
        let item = presets.randomElement() ?? presets[0]
        addEntry(title: item.0, amount: item.1, time: Date(), categoryID: item.2, source: .voice)
    }

    func addEntry(title: String, amount: Double, time: Date, categoryID: String, source: EntrySource) {
        let entry = LedgerEntry(title: title, amount: amount, categoryID: categoryID, time: time, source: source, currencySymbol: currency.symbol)
        entries.insert(entry, at: 0)
    }

    func clearEntries() {
        entries = []
    }

    func deleteCategory(_ category: LedgerCategory) throws {
        guard categories.count > 1 else {
            throw LedgerError.minimumCategory
        }
        categories.removeAll { $0.id == category.id }
    }

    func saveCategory(id: String?, name: String, symbol: String, colorName: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id, let index = categories.firstIndex(where: { $0.id == id }) {
            categories[index].name = trimmed
            categories[index].symbol = symbol
            categories[index].colorName = colorName
        } else {
            categories.append(LedgerCategory(name: trimmed, symbol: symbol, colorName: colorName))
        }
    }

    func stats(for period: StatsPeriod) -> LedgerStats {
        let now = Date()
        let filtered = entries.filter { period.contains($0.time, comparedTo: now) }
        var buckets: [String: Double] = [:]
        var distribution: [String: Double] = [:]

        for entry in filtered {
            buckets[period.bucketLabel(for: entry.time), default: 0] += entry.amount
            distribution[entry.categoryID, default: 0] += entry.amount
        }

        let trend = buckets
            .map { ($0.key, $0.value) }
            .sorted { period.sortKey($0.0) < period.sortKey($1.0) }

        let totals = distribution
            .map { categoryID, total in
                let category = category(for: categoryID)
                return CategoryTotal(id: categoryID, name: category.name, total: total, color: category.color)
            }
            .sorted { $0.total > $1.total }

        let total = filtered.reduce(0) { $0 + $1.amount }
        return LedgerStats(total: total, count: filtered.count, average: filtered.isEmpty ? 0 : total / Double(filtered.count), trend: trend, distribution: totals)
    }
}

private struct LedgerEntry: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var amount: Double
    var categoryID: String
    var time: Date
    var source: EntrySource
    var currencySymbol = "¥"

    var formattedAmount: String {
        "\(currencySymbol)\(String(format: "%.2f", amount))"
    }

    static let defaults: [LedgerEntry] = [
        .sample("早餐豆浆油条", 18, "food", 0, 8, 10, .manual),
        .sample("打车去公司", 36, "transport", 0, 9, 5, .voice),
        .sample("午餐轻食", 42, "food", 0, 12, 28, .voice),
        .sample("咖啡续命", 24, "food", 0, 15, 16, .manual),
        .sample("超市补货", 96, "groceries", -1, 20, 5, .manual),
        .sample("地铁通勤", 8, "transport", -1, 8, 42, .voice),
        .sample("电影票", 68, "entertainment", -2, 21, 10, .manual),
        .sample("护手霜", 59, "shopping", -3, 19, 25, .manual),
        .sample("晚餐火锅", 138, "food", -5, 19, 18, .voice),
        .sample("健身房月卡", 299, "health", -9, 18, 35, .manual),
        .sample("换季衬衫", 249, "shopping", -16, 13, 2, .manual),
        .sample("周末出游高铁", 214, "transport", -28, 9, 50, .manual),
        .sample("咖啡豆", 88, "groceries", -41, 17, 20, .manual),
        .sample("朋友聚餐", 176, "food", -58, 20, 16, .voice),
        .sample("年费体检", 620, "health", -93, 10, 0, .manual)
    ]

    private static func sample(_ title: String, _ amount: Double, _ categoryID: String, _ dayOffset: Int, _ hour: Int, _ minute: Int, _ source: EntrySource) -> LedgerEntry {
        var date = Calendar.current.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date()
        date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
        return LedgerEntry(title: title, amount: amount, categoryID: categoryID, time: date, source: source)
    }
}

private struct LedgerCategory: Identifiable, Equatable {
    let id: String
    var name: String
    var symbol: String
    var colorName: String

    var color: Color {
        switch colorName {
        case "green": return Theme.green
        case "gold": return Theme.gold
        case "brown": return Theme.brown
        case "purple": return Color(red: 0.56, green: 0.36, blue: 0.78)
        case "rose": return Color(red: 0.85, green: 0.37, blue: 0.45)
        default: return Theme.accent
        }
    }

    var hex: String {
        switch colorName {
        case "green": return "#2D7D5B"
        case "gold": return "#D7AB52"
        case "brown": return "#8E6E53"
        case "purple": return "#9A5FD1"
        case "rose": return "#D85F74"
        default: return "#C76F3D"
        }
    }

    init(id: String = UUID().uuidString, name: String, symbol: String, colorName: String) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorName = colorName
    }

    static let defaults: [LedgerCategory] = [
        LedgerCategory(id: "food", name: "餐饮", symbol: "fork.knife", colorName: "accent"),
        LedgerCategory(id: "transport", name: "交通", symbol: "car.fill", colorName: "green"),
        LedgerCategory(id: "shopping", name: "购物", symbol: "bag.fill", colorName: "gold"),
        LedgerCategory(id: "groceries", name: "日用", symbol: "basket.fill", colorName: "brown"),
        LedgerCategory(id: "entertainment", name: "娱乐", symbol: "film.fill", colorName: "purple"),
        LedgerCategory(id: "health", name: "健康", symbol: "heart.fill", colorName: "rose")
    ]

    static let uncategorized = LedgerCategory(id: "uncategorized", name: "未分类", symbol: "receipt.fill", colorName: "brown")
}

private struct HistoryGroup: Identifiable {
    let id = UUID()
    let date: Date
    let items: [LedgerEntry]

    var total: Double {
        items.reduce(0) { $0 + $1.amount }
    }

    var dateLabel: String {
        date.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month(.wide).day().weekday(.wide))
    }
}

private struct LedgerStats {
    let total: Double
    let count: Int
    let average: Double
    let trend: [(String, Double)]
    let distribution: [CategoryTotal]
}

private struct CategoryTotal: Identifiable {
    let id: String
    let name: String
    let total: Double
    let color: Color
}

private enum EntrySource {
    case voice
    case manual

    var title: String {
        switch self {
        case .voice: return "语音"
        case .manual: return "手动"
        }
    }
}

private enum CurrencyKind: String, CaseIterable, Identifiable {
    case cny
    case usd
    case eur

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cny: return "人民币"
        case .usd: return "美元"
        case .eur: return "欧元"
        }
    }

    var symbol: String {
        switch self {
        case .cny: return "¥"
        case .usd: return "$"
        case .eur: return "€"
        }
    }
}

private enum StatsPeriod: String, CaseIterable, Identifiable {
    case month
    case quarter
    case year

    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: return "月"
        case .quarter: return "季度"
        case .year: return "年"
        }
    }

    var summaryLabel: String {
        switch self {
        case .month: return "本月"
        case .quarter: return "本季度"
        case .year: return "本年"
        }
    }

    func contains(_ date: Date, comparedTo now: Date) -> Bool {
        let calendar = Calendar.current
        switch self {
        case .month:
            return calendar.isDate(date, equalTo: now, toGranularity: .month)
        case .quarter:
            let dateQuarter = calendar.component(.month, from: date) / 4
            let nowQuarter = calendar.component(.month, from: now) / 4
            return calendar.component(.year, from: date) == calendar.component(.year, from: now) && dateQuarter == nowQuarter
        case .year:
            return calendar.isDate(date, equalTo: now, toGranularity: .year)
        }
    }

    func bucketLabel(for date: Date) -> String {
        let calendar = Calendar.current
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        switch self {
        case .month:
            return "\(month)/\(day)"
        case .quarter, .year:
            return "\(month)月"
        }
    }

    func sortKey(_ label: String) -> Int {
        if label.contains("/") {
            let parts = label.split(separator: "/").compactMap { Int($0) }
            return (parts.first ?? 0) * 100 + (parts.dropFirst().first ?? 0)
        }
        return Int(label.replacingOccurrences(of: "月", with: "")) ?? 0
    }
}

private enum HistoryFilter: String, CaseIterable, Identifiable {
    case all
    case week
    case month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .week: return "最近7天"
        case .month: return "本月"
        }
    }

    func contains(_ date: Date) -> Bool {
        let calendar = Calendar.current
        switch self {
        case .all:
            return true
        case .week:
            let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date())) ?? Date()
            return date >= start
        case .month:
            return calendar.isDate(date, equalTo: Date(), toGranularity: .month)
        }
    }
}

private enum LedgerError: LocalizedError {
    case minimumCategory

    var errorDescription: String? {
        "至少保留一个分类"
    }
}

private enum Theme {
    static let bg = Color(red: 0.96, green: 0.93, blue: 0.89)
    static let bgDeep = Color(red: 0.94, green: 0.90, blue: 0.84)
    static let cardSolid = Color(red: 1.00, green: 0.98, blue: 0.95)
    static let line = Color(red: 0.41, green: 0.31, blue: 0.21).opacity(0.12)
    static let ink = Color(red: 0.14, green: 0.09, blue: 0.04)
    static let muted = Color(red: 0.49, green: 0.40, blue: 0.31)
    static let accent = Color(red: 0.78, green: 0.44, blue: 0.24)
    static let accentStrong = Color(red: 0.67, green: 0.31, blue: 0.13)
    static let green = Color(red: 0.18, green: 0.49, blue: 0.36)
    static let gold = Color(red: 0.84, green: 0.67, blue: 0.32)
    static let brown = Color(red: 0.56, green: 0.43, blue: 0.33)
    static let danger = Color(red: 0.79, green: 0.29, blue: 0.29)

    static var background: LinearGradient {
        LinearGradient(colors: [Color(red: 0.98, green: 0.95, blue: 0.92), bgDeep], startPoint: .top, endPoint: .bottom)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
