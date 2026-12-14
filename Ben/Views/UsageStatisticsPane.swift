import AppKit
import SwiftUI

struct UsageStatisticsPane: View {
    @ObservedObject var statistics: UsageStatistics
    @State private var date = Date.now
    @State private var confirmsClear = false
    @State private var hoveredDay: Date?

    var body: some View {
        let summary = statistics.summary(at: date)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 32) {
                        metric("今日", count: summary.today)
                        metric("近 7 天", count: summary.lastSevenDays)
                    }
                    Divider()
                    HStack {
                        Text("最近 12 周").font(.headline)
                        Spacer()
                        Text("悬停查看每日次数").font(.caption).foregroundStyle(.secondary)
                    }
                    heatmap(summary.weeks)
                    legend
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))

                Toggle("记录翻译次数", isOn: Binding(
                    get: { statistics.isEnabled }, set: { statistics.setEnabled($0) }
                ))
                Text(statistics.isEnabled
                     ? "仅在本机保存每日次数，不保存翻译内容，也不会上传。"
                     : "已暂停记录，已有统计会保留。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = statistics.storageError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                Button("清空统计…", role: .destructive) { confirmsClear = true }
            }
            .padding(20)
        }
        .alert("清空使用统计？", isPresented: $confirmsClear) {
            Button("取消", role: .cancel) {}
            Button("清空统计", role: .destructive) { statistics.clear() }
        } message: {
            Text("之前的每日次数会被清除。此操作无法撤销。")
        }
        .onAppear { date = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in date = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in date = .now }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in date = .now }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in hoveredDay = nil }
    }

    private func metric(_ title: String, count: Int?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(count.map { $0.formatted() } ?? "—")
                .font(.title2.weight(.semibold).monospacedDigit())
                .accessibilityLabel(count.map { "\($0.formatted()) 次" } ?? "未记录")
        }
        .accessibilityElement(children: .combine)
    }

    private func heatmap(_ weeks: [[UsageStatistics.Day]]) -> some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 4) {
                Color.clear.frame(width: 22, height: 16)
                ForEach(0..<7, id: \.self) { weekday in
                    Text(weekday == 0 ? "一" : weekday == 2 ? "三" : weekday == 4 ? "五" : weekday == 6 ? "日" : "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 21, alignment: .leading)
                }
            }
            .accessibilityHidden(true)
            ForEach(weeks.indices, id: \.self) { index in
                let days = weeks[index]
                VStack(alignment: .leading, spacing: 4) {
                    let month = days.first { calendar.component(.day, from: $0.date) == 1 }
                    Text(month.map { "\(calendar.component(.month, from: $0.date))月" } ?? "")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(width: 24, height: 16, alignment: .leading)
                        .accessibilityHidden(true)
                    ForEach(days, id: \.date) { day in
                        if day.isFuture {
                            Color.clear.frame(width: 24, height: 21).accessibilityHidden(true)
                        } else {
                            dayTile(day)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("每日翻译次数热力图")
        .overlayPreferenceValue(HeatmapTooltipKey.self) { tooltip in
            if let tooltip {
                GeometryReader { geometry in
                    let bounds = geometry[tooltip.anchor]
                    let width = min(220, geometry.size.width)
                    Text(tooltip.text)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary.opacity(0.25)) }
                        .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                        .frame(width: width)
                        .position(x: min(max(bounds.midX, width / 2), geometry.size.width - width / 2),
                                  y: bounds.minY - 18)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private func dayTile(_ day: UsageStatistics.Day) -> some View {
        let date = day.date.formatted(.dateTime.year().month(.wide).day().locale(Locale(identifier: "zh-Hans")))
        let description = "\(date) · \(day.count.map { "翻译 \($0.formatted()) 次" } ?? "未记录")"
        return tile(day.count)
            .frame(width: 24, height: 21)
            .contentShape(Rectangle())
            .onHover { isInside in
                if isInside {
                    hoveredDay = day.date
                } else if hoveredDay == day.date {
                    hoveredDay = nil
                }
            }
            .anchorPreference(key: HeatmapTooltipKey.self, value: .bounds) { anchor in
                hoveredDay == day.date ? .init(anchor: anchor, text: description) : nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(description)
    }

    private var legend: some View {
        HStack(spacing: 6) {
            tile(nil).frame(width: 12, height: 12)
            Text("未记录")
            Spacer()
            Text("0 次")
            ForEach([0, 1, 3, 6, 10], id: \.self) { count in
                tile(count).frame(width: 12, height: 12)
            }
            Text("10+ 次")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func tile(_ count: Int?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        return shape.fill(color(for: count))
            .overlay { if count == nil { shape.strokeBorder(.secondary.opacity(0.27), style: StrokeStyle(dash: [2, 2])) } }
    }

    private func color(for count: Int?) -> Color {
        guard let count else { return .clear }
        switch count {
        case 0: return .secondary.opacity(0.16)
        case 1...2: return .teal.opacity(0.30)
        case 3...5: return .teal.opacity(0.48)
        case 6...9: return .teal.opacity(0.70)
        default: return .teal
        }
    }
}

private struct HeatmapTooltipKey: PreferenceKey {
    struct Tooltip {
        let anchor: Anchor<CGRect>
        let text: String
    }

    static var defaultValue: Tooltip? { nil }

    static func reduce(value: inout Tooltip?, nextValue: () -> Tooltip?) {
        value = nextValue() ?? value
    }
}
