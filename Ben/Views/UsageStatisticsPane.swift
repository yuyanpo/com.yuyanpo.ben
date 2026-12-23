import AppKit
import SwiftUI

struct UsageStatisticsPane: View {
    @ObservedObject var statistics: UsageStatistics
    @State private var date = Date.now
    @State private var confirmsClear = false
    @State private var hoveredDay: Date?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let cellSize: CGFloat = 10
    private let gap: CGFloat = 3

    var body: some View {
        let summary = statistics.summary(at: date)
        Form {
            Section {
                Toggle("记录翻译次数", isOn: Binding(
                    get: { statistics.isEnabled }, set: { statistics.setEnabled($0) }
                ))
                .toggleStyle(.switch)
            } footer: {
                Text(statistics.isEnabled
                     ? "仅在本机保存每日次数，不保存翻译内容，也不会上传。"
                     : "已暂停记录，已有统计会保留。")
                if let error = statistics.storageError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
            Section {
                HStack(spacing: 18) {
                    metric("今日", count: summary.today)
                    Divider().frame(height: 36)
                    metric("近 7 天", count: summary.lastSevenDays)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 12) {
                    Text("最近 \(summary.weeks.count) 周")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    heatmap(summary)
                    legend
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            Section {
                Button("清空统计…", role: .destructive) { confirmsClear = true }
            }
        }
        .formStyle(.grouped)
        .contentMargins(.top, 0, for: .scrollContent)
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
                .font(.title.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .accessibilityLabel(count.map { "\($0.formatted()) 次" } ?? "未记录")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func heatmap(_ summary: UsageStatistics.Summary) -> some View {
        let weeks = summary.weeks
        let levels = summary.heatmapLevels
        let calendar = Calendar(identifier: .gregorian)
        let months = weeks.map { days in
            days.last(where: { !$0.isFuture }).map { calendar.component(.month, from: $0.date) }
        }
        let monthLabels = months.indices.map { index -> String in
            guard let month = months[index] else { return "" }
            if index == 0 {
                guard months.dropFirst(2).first == month else { return "" }
            } else if months[index - 1] == month {
                return ""
            }
            return "\(month)月"
        }
        return HStack(alignment: .top, spacing: gap) {
            VStack(spacing: gap) {
                Color.clear.frame(width: 18, height: 16)
                ForEach(0..<7, id: \.self) { weekday in
                    Text(weekday == 0 ? "一" : weekday == 2 ? "三" : weekday == 4 ? "五" : weekday == 6 ? "日" : "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: cellSize, alignment: .leading)
                }
            }
            .accessibilityHidden(true)
            ForEach(weeks.indices, id: \.self) { index in
                let days = weeks[index]
                VStack(alignment: .leading, spacing: gap) {
                    Text(monthLabels[index])
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(width: cellSize, height: 16, alignment: index == weeks.count - 1 ? .trailing : .leading)
                        .accessibilityHidden(true)
                    ForEach(days, id: \.date) { day in
                        if day.isFuture {
                            Color.clear.frame(width: cellSize, height: cellSize).accessibilityHidden(true)
                        } else {
                            dayTile(day, level: levels[day.count ?? 0, default: 0])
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
                    let rightEdge = geometry.size.width + 8
                    let bubbleBottom = bounds.minY - 9
                    let fill = Color(white: 0.16)
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                            .fill(fill)
                            .frame(width: 7, height: 7)
                            .rotationEffect(.degrees(45))
                            .position(x: bounds.midX, y: bubbleBottom)
                        Text(tooltip.text)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .foregroundStyle(.white)
                            .background(fill, in: RoundedRectangle(cornerRadius: 6))
                            .visualEffect { content, proxy in
                                let width = proxy.size.width
                                let left = min(max(0, bounds.midX - width / 2), rightEdge - width)
                                return content.offset(x: left, y: bubbleBottom - proxy.size.height)
                            }
                    }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private func dayTile(_ day: UsageStatistics.Day, level: Int) -> some View {
        let date = day.date.formatted(.dateTime.year().month(.wide).day().locale(Locale(identifier: "zh-Hans")))
        let description = "\(date) · 翻译 \((day.count ?? 0).formatted()) 次"
        let isHovered = hoveredDay == day.date
        return tile(level)
            .scaleEffect(isHovered ? 1.3 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
            .frame(width: cellSize, height: cellSize)
            .contentShape(Rectangle())
            .onHover { isInside in
                if isInside {
                    hoveredDay = day.date
                } else if hoveredDay == day.date {
                    hoveredDay = nil
                }
            }
            .anchorPreference(key: HeatmapTooltipKey.self, value: .bounds) { anchor in
                isHovered ? .init(anchor: anchor, text: description) : nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(description)
    }

    private var legend: some View {
        HStack(spacing: gap) {
            Text("悬停查看每日次数")
            Spacer()
            Text("少").padding(.trailing, 2)
            tile(0)
            ForEach(UsageStatistics.Summary.positiveLevels, id: \.self) { level in
                tile(level)
            }
            Text("多").padding(.leading, 2)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func tile(_ level: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        return shape.fill(color(for: level))
            .overlay { shape.strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
            .frame(width: cellSize, height: cellSize)
    }

    private static let lightPalette = [0xeff2f5, 0xaceebb, 0x4ac26b, 0x2da44e, 0x1a7f37, 0x116329]
    private static let darkPalette = [0x30363d, 0x0e4429, 0x006d32, 0x238636, 0x2ea043, 0x56d364]

    private func color(for level: Int) -> Color {
        let rgb = (colorScheme == .dark ? Self.darkPalette : Self.lightPalette)[level]
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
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
