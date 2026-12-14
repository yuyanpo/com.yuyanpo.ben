import AppKit
import SwiftUI

struct SettingsView: View {
    private enum Page: CaseIterable {
        case translation
        case shortcutsAndPermissions
        case usageStatistics

        var title: String {
            switch self {
            case .translation: "翻译"
            case .shortcutsAndPermissions: "快捷键与权限"
            case .usageStatistics: "使用统计"
            }
        }

        var icon: String {
            switch self {
            case .translation: "character.bubble"
            case .shortcutsAndPermissions: "keyboard"
            case .usageStatistics: "chart.bar.xaxis"
            }
        }

        var iconColor: Color {
            switch self {
            case .translation: .blue
            case .shortcutsAndPermissions: .indigo
            case .usageStatistics: .teal
            }
        }
    }

    static let contentSize = NSSize(width: 620, height: 580)
    private static let sidebarWidth: CGFloat = 182

    static func install(in window: NSWindow, model: TranslationViewModel,
                        reader: SelectedTextReader, shortcuts: GlobalShortcut, usageStatistics: UsageStatistics) {
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.toolbar = NSToolbar(identifier: "Ben.Settings")
        window.titlebarSeparatorStyle = .none

        let headerHeight = headerHeight(for: window)
        let header = SettingsHeaderView(title: Page.translation.title,
                                        width: window.frame.width - sidebarWidth - 1, height: headerHeight)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = header
        accessory.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(accessory)
        window.contentView = NSHostingView(rootView: SettingsView(
            model: model, reader: reader, shortcuts: shortcuts, usageStatistics: usageStatistics, headerHeight: headerHeight,
            updateTitle: { header.title = $0 }
        ))
    }

    private static func headerHeight(for window: NSWindow) -> CGFloat {
        guard let closeButton = window.standardWindowButton(.closeButton), closeButton.superview != nil else {
            return 52
        }
        closeButton.superview?.layoutSubtreeIfNeeded()
        let buttonFrame = closeButton.convert(closeButton.bounds, to: nil)
        return 2 * (window.frame.height - buttonFrame.midY)
    }

    let model: TranslationViewModel
    let reader: SelectedTextReader
    let shortcuts: GlobalShortcut
    let usageStatistics: UsageStatistics
    let headerHeight: CGFloat
    let updateTitle: (String) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @State private var selectedPage: Page = .translation

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: headerHeight + 1)
                switch selectedPage {
                case .translation:
                    TranslationSettingsPane(model: model)
                case .shortcutsAndPermissions:
                    ShortcutSettingsPane(reader: reader, shortcuts: shortcuts)
                case .usageStatistics:
                    UsageStatisticsPane(statistics: usageStatistics)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: selectedPage) { _, page in
            updateTitle(page.title)
            if page == .shortcutsAndPermissions {
                reader.refreshPermission()
            } else {
                shortcuts.endRecording()
            }
        }
        .onAppear {
            updateTitle(selectedPage.title)
            reader.refreshPermission()
        }
        .onDisappear { shortcuts.endRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            shortcuts.endRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            shortcuts.endRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reader.refreshPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            reader.refreshPermission()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: headerHeight)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                ForEach(Page.allCases, id: \.self) { page in
                    sidebarRow(page)
                }
            }
            .padding(.horizontal, 9)
            .padding(.top, 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("设置分类")
        }
        .frame(width: Self.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            Rectangle()
                .fill(colorScheme == .dark ? .white.opacity(0.055) : .black.opacity(0.065))
        }
    }

    private func sidebarRow(_ page: Page) -> some View {
        let isSelected = page == selectedPage
        let selection = appearsActive
            ? Color(nsColor: .selectedContentBackgroundColor).opacity(colorScheme == .dark ? 0.30 : 0.17)
            : Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
        return Button {
            selectedPage = page
        } label: {
            HStack(spacing: 8) {
                Image(systemName: page.icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(page.iconColor, in: RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
                Text(page.title)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(isSelected ? selection : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private final class SettingsHeaderView: NSView {
    private let label: NSTextField
    private let separator = NSBox()
    private let headerHeight: CGFloat

    var title: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            needsLayout = true
        }
    }

    init(title: String, width: CGFloat, height: CGFloat) {
        label = NSTextField(labelWithString: title)
        headerHeight = height
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        separator.boxType = .separator
        addSubview(label)
        addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let labelSize = label.intrinsicContentSize
        label.frame = NSRect(x: 20, y: bounds.maxY - (headerHeight + labelSize.height) / 2,
                             width: labelSize.width, height: labelSize.height)
        separator.frame = NSRect(x: 0, y: bounds.maxY - headerHeight - 1, width: bounds.width, height: 1)
    }
}

private struct TranslationSettingsPane: View {
    @ObservedObject var model: TranslationViewModel
    @AppStorage("translationDirection") private var direction = TranslationDirection.automatic.rawValue

    var body: some View {
        Form {
            Section {
                Picker("默认服务", selection: Binding(
                    get: { model.selectedProvider },
                    set: { model.selectProvider($0) }
                )) {
                    ForEach(TranslationProviderID.allCases) { value in
                        Text("\(value.title) · \(value.kind)").tag(value)
                    }
                }
                Text(model.selectedProvider.summary)
                    .font(.caption).foregroundStyle(.secondary)
                Picker("翻译方向", selection: $direction) {
                    ForEach(TranslationDirection.allCases) { value in
                        Text(value.title).tag(value.rawValue)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("翻译时会联网，将原文发送给所选服务。切换服务后，下次翻译生效；失败时不会自动切换。")
                    Text("不保存翻译历史，不记录原文和译文。公开免费接口可能限流或调整。")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .contentMargins(.top, 0, for: .scrollContent)
    }
}

private struct ShortcutSettingsPane: View {
    @ObservedObject var reader: SelectedTextReader
    @ObservedObject var shortcuts: GlobalShortcut
    @State private var showsShortcutHelp = false

    var body: some View {
        Form {
            Section("全局快捷键") {
                ForEach(ShortcutAction.allCases) { action in
                    shortcutRow(action)
                        .transaction { $0.animation = nil }
                }
                shortcutFeedback
                    .transaction { $0.animation = nil }
            }
            Section("辅助功能权限") {
                HStack(spacing: 4) {
                    Image(systemName: reader.hasPermission ? "checkmark.circle" : "lock")
                    Text(reader.hasPermission ? "已授权" : "尚未授权")
                }
                .foregroundStyle(reader.hasPermission ? Color.green : Color.secondary)
                .accessibilityElement(children: .combine)
                Text("Ben 在你按快捷键时读取其他软件中选中的文字。手动输入不需要此权限。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("请求授权", action: reader.requestPermission)
                    Button("打开系统设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Button("刷新状态") { reader.refreshPermission() }
                }
                if !reader.hasPermission {
                    Text("系统已开启但这里仍未授权时，请退出并重新打开 Ben。若仍无效，请在系统设置中移除旧 Ben，再添加当前应用。开发版本重新构建后可能需要重新授权。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("在 Finder 中显示当前 Ben") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .contentMargins(.top, 0, for: .scrollContent)
    }

    private func shortcutRow(_ action: ShortcutAction) -> some View {
        HStack(spacing: 12) {
            Text(action.title)
            Spacer(minLength: 12)
            ShortcutRecorder(shortcuts: shortcuts, action: action)
                .frame(width: 120, height: 24)
            Button {
                shortcuts.update(action.defaultShortcut, for: action)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(shortcuts.recordingAction != nil ||
                      (shortcuts.shortcut(for: action) == action.defaultShortcut && shortcuts.isRegistered(action)))
            .help("恢复默认快捷键 \(action.defaultShortcut.display)")
            .accessibilityLabel("恢复\(action.title)默认快捷键")
        }
    }

    private var shortcutError: String? {
        if let action = shortcuts.recordingAction {
            return shortcuts.editErrors[action]
        }
        return ShortcutAction.allCases.compactMap {
            shortcuts.editErrors[$0] ?? shortcuts.registrationErrors[$0]
        }.first
    }

    // Keep the same space in every state, including registration failures on the other shortcut.
    private var shortcutFeedback: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(shortcutError ?? (shortcuts.recordingAction != nil
                ? "按下新的组合键，Esc 取消。"
                : "点击快捷键修改，包含 ⌘、⌥ 或 ⌃。"))
                .font(.caption)
                .foregroundStyle(shortcutError == nil ? Color.secondary : Color.orange)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(shortcutError ?? "点击快捷键后按下新组合，Esc 取消。")
            Button("重试") { shortcuts.register() }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .opacity(!shortcuts.registrationErrors.isEmpty && shortcuts.recordingAction == nil ? 1 : 0)
                .disabled(shortcuts.registrationErrors.isEmpty || shortcuts.recordingAction != nil)
                .accessibilityHidden(shortcuts.registrationErrors.isEmpty || shortcuts.recordingAction != nil)
            Button { showsShortcutHelp.toggle() } label: {
                Image(systemName: "info.circle")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("快捷键与冲突检测说明")
            .accessibilityLabel("快捷键与冲突检测说明")
            .popover(isPresented: $showsShortcutHelp, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("快捷键说明").font(.headline)
                    Text("点击快捷键后按新的组合键，成功后自动保存。按 Esc 或点击其他位置取消。右侧复原按钮恢复默认组合。")
                    Text("保存时检查 Ben、macOS 系统和其他应用独占注册的全局快捷键。检测到冲突会保留原设置。")
                    Text("macOS 无法可靠检测其他应用的非独占快捷键或底层键盘监听。")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
                .padding(16)
                .frame(width: 300, alignment: .leading)
            }
        }
        .frame(height: 24)
    }
}
