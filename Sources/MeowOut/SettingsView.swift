import SwiftUI
import Cocoa

struct SettingsView: View {
    @Bindable var state: AppState
    @Bindable var launchManager = LaunchManager.shared
    @Environment(\.openWindow) private var openWindow
    @State private var isAwaitingAccessibility = false
    @State private var accessibilityStatus = AXIsProcessTrusted()
    @State private var history = NavigationHistory(root: SettingsRoute.tab("rest"))
    @State private var showingRestoreDefaultsConfirmation = false

    @ObservedObject private var power = PowerAssertionService.shared
    @AppStorage("batteryProtectionThreshold") private var batteryProtectionThreshold = 0
    @AppStorage("showSystemMonitorCard") private var showSystemMonitorCard = true

    private var sidebarSections: [SidebarSection] {
        let hasPendingUpdate = UpdateChecker.shared.hasPendingUpdate
        let lang = state.language
        return [
            SidebarSection(id: "health", title: I18n.localized("settings_group_health", language: lang), items: [
                SidebarItem(id: "rest", title: I18n.localized("settings_tab_health", language: lang), icon: "heart.text.square", iconColor: .pink),
                SidebarItem(id: "behavior", title: I18n.localized("settings_section_behavior", language: lang), icon: "cat.circle", iconColor: .orange),
            ]),
            SidebarSection(id: "system", title: I18n.localized("settings_group_system", language: lang), items: [
                SidebarItem(id: "general", title: I18n.localized("settings_tab_general", language: lang), icon: "gearshape", iconColor: Color(nsColor: .systemGray)),
                SidebarItem(id: "power", title: I18n.localized("settings_tab_power", language: lang), icon: "bolt.circle", iconColor: .teal),
                SidebarItem(id: "permissions", title: I18n.localized("settings_tab_permissions", language: lang), icon: "lock.shield", iconColor: .blue),
                SidebarItem(id: "about", title: I18n.localized("settings_subtab_about", language: lang), icon: "info.circle", iconColor: .brown, hasBadge: hasPendingUpdate),
            ]),
        ]
    }

    var body: some View {
        // 侧栏刻意常驻，不允许折叠；正因为固定成 .all，SwiftUI 自动注入的侧栏开关点了也不生效，
        // 才需要下面 .toolbar(removing: .sidebarToggle) 把它摘掉，别当成死代码删。
        NavigationSplitView(columnVisibility: .constant(.all)) {
            SidebarList(sections: sidebarSections, selection: sidebarSelection)
        } detail: {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    detailPane
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(currentPageTitle)
        .toolbar(removing: .sidebarToggle)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    history.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!history.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
                .help(I18n.localized("settings_nav_back", language: state.language))
                .accessibilityLabel(I18n.localized("settings_nav_back", language: state.language))

                Button {
                    history.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!history.canGoForward)
                .keyboardShortcut("]", modifiers: .command)
                .help(I18n.localized("settings_nav_forward", language: state.language))
                .accessibilityLabel(I18n.localized("settings_nav_forward", language: state.language))
            }
        }
        .frame(minWidth: 620, idealWidth: 660, minHeight: 560, idealHeight: 580)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willBecomeActiveNotification)) { _ in
            let trusted = AXIsProcessTrusted()
            accessibilityStatus = trusted
            if trusted {
                if isAwaitingAccessibility {
                    state.enableGlobalKeyboardScold = true
                    isAwaitingAccessibility = false
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToPermissionsTab"))) { _ in
            history.push(.tab("permissions"))
        }
        .onAppear {
            power.refreshPasswordlessStatus()
            applyPendingNavigationTarget()
        }
        .onChange(of: state.settingsNavigationTarget) { _, _ in
            applyPendingNavigationTarget()
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        switch history.current {
        case .statistics:
            StatsView(state: state)
        case .tab(let id):
            switch id {
            case "behavior": behaviorCards
            case "permissions": permissionsCards
            case "general": generalCards
            case "power": powerCards
            case "about": aboutCards
            default: restCards
            }
        }
    }

    /// 工具栏标题跟随当前路由：钻进子页时显示该页自己的名字，与 macOS 系统设置的钻取体验一致。
    private var currentPageTitle: String {
        switch history.current {
        case .statistics:
            return I18n.localized("stats_page_title", language: state.language)
        case .tab(let id):
            return sidebarSections.flatMap(\.items).first { $0.id == id }?.title
                ?? I18n.localized("settings_window_title", language: state.language)
        }
    }

    /// 侧栏选中与导航历史的双向映射。
    /// 读方向由当前路由推导；写方向里「点回已高亮的父页签」要能退出子页，其余重复点击不产生历史。
    private var sidebarSelection: Binding<String?> {
        Binding(
            get: { history.current.highlightedSidebarID },
            set: { newValue in
                guard let id = newValue else { return }   // List 允许点空白清空选中，这里不接受
                switch history.current {
                case .tab(let currentID) where currentID == id:
                    return                                // 已停在该页根，无操作
                default:
                    history.push(.tab(id))                // 含「从统计页退回健康作息根」
                }
            }
        )
    }

    private func applyPendingNavigationTarget() {
        switch state.settingsNavigationTarget {
        case .update:
            history.push(.tab("about"))
            state.settingsNavigationTarget = nil
        case .permissions:
            history.push(.tab("permissions"))
            state.settingsNavigationTarget = nil
        case .statistics:
            // 设置窗口常驻复用，用户关窗时可能正停在统计页，此时 push(.tab("rest")) 不是空操作，
            // 会在历史里压出 [.., rest, statistics, rest, statistics]，返回键第二次会又回到刚离开的页
            guard history.current != .statistics else {
                state.settingsNavigationTarget = nil
                return
            }
            // 推两层，让返回键的行为与用户从健康作息页手动进入时一致
            history.push(.tab("rest"))
            history.push(.statistics)
            state.settingsNavigationTarget = nil
        case nil:
            break
        }
    }

    @ViewBuilder
    private var restCards: some View {
        VStack(spacing: 20) {
        // 分组 1：工时休息（首分组不带标题，与其他 tab 一致）
        SettingsGroup {
            SettingsRow(I18n.localized("rest_reminder_enabled", language: state.language),
                        description: I18n.localized("rest_reminder_enabled_desc", language: state.language)) {
                Toggle("", isOn: $state.enableRestReminder)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Group {
                SettingsRowDivider()
                SettingsRow(I18n.localized("rest_pet_animation_enabled", language: state.language),
                            description: I18n.localized("rest_pet_animation_enabled_desc", language: state.language)) {
                    Toggle("", isOn: $state.enableTrayPetAnimation)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                SettingsRowDivider()
                PresetValueRow(title: I18n.localized("settings_work_duration", language: state.language),
                               description: I18n.localized("settings_work_duration_desc", language: state.language),
                               value: $state.workDurationMinutes,
                               preset: .workDuration,
                               unitKey: "unit_minutes_short",
                               language: state.language)
                SettingsRowDivider()
                PresetValueRow(title: I18n.localized("settings_rest_duration", language: state.language),
                               description: I18n.localized("settings_rest_duration_desc", language: state.language),
                               value: $state.restDurationMinutes,
                               preset: .restDuration,
                               unitKey: "unit_minutes_short",
                               language: state.language)
                SettingsRowDivider()
                PresetValueRow(title: I18n.localized("settings_alert_notice", language: state.language),
                               description: I18n.localized("settings_alert_notice_desc", language: state.language),
                               value: $state.alertBeforeRestMinutes,
                               preset: .alertBefore,
                               unitKey: "unit_minutes_short",
                               language: state.language)
                SettingsRowDivider()
                PresetValueRow(title: I18n.localized("settings_rest_to_reset", language: state.language),
                               description: I18n.localized("settings_rest_to_reset_desc", language: state.language),
                               value: $state.restToResetMinutes,
                               preset: .restToReset,
                               unitKey: "unit_minutes_short",
                               language: state.language)
            }
            .disabled(!state.enableRestReminder)
            .opacity(state.enableRestReminder ? 1.0 : 0.5)
        }

        // 分组 2：喝水提醒
        SettingsGroup(I18n.localized("settings_subtab_water", language: state.language)) {
            SettingsRow(I18n.localized("water_settings_enabled", language: state.language)) {
                Toggle("", isOn: $state.waterReminderEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Group {
                SettingsRowDivider()
                SettingsRow(I18n.localized("water_settings_mode", language: state.language)) {
                    Picker("", selection: $state.waterReminderMode) {
                        Text(I18n.localized("water_settings_mode_rhythm", language: state.language)).tag(AppState.WaterReminderMode.followRhythm)
                        Text(I18n.localized("water_settings_mode_custom", language: state.language)).tag(AppState.WaterReminderMode.custom)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                if state.waterReminderMode == .custom {
                    SettingsRowDivider()
                    PresetValueRow(title: I18n.localized("water_settings_interval", language: state.language),
                                   value: $state.waterCustomInterval,
                                   preset: .waterInterval,
                                   unitKey: "unit_minutes_short",
                                   language: state.language)
                }
            }
            .disabled(!state.waterReminderEnabled)
            .opacity(state.waterReminderEnabled ? 1.0 : 0.5)
        }
        .disabled(!state.enableRestReminder)
        .opacity(state.enableRestReminder ? 1.0 : 0.5)

        // 分组 3：每日目标
        SettingsGroup(I18n.localized("settings_subtab_daily_goals", language: state.language)) {
            PresetValueRow(title: I18n.localized("stats_todays_goal", language: state.language),
                           value: $state.dailyWorkGoal,
                           preset: .dailyWorkGoal,
                           unitKey: "unit_hours",
                           language: state.language)
            SettingsRowDivider()
            PresetValueRow(title: I18n.localized("water_settings_goal", language: state.language),
                           value: $state.dailyWaterGoal,
                           preset: .dailyWaterGoal,
                           unitKey: "unit_cups",
                           language: state.language)
        }

        // 分组 4：统计入口（统计是推进出去的独立页，不受本页「恢复默认」影响）
        SettingsGroup {
            SettingsRow(I18n.localized("stats_settings_entry_title", language: state.language),
                        description: I18n.localized("stats_settings_entry_desc", language: state.language)) {
                Button(action: { history.push(.statistics) }) {
                    Text(I18n.localized("stats_settings_entry_btn", language: state.language))
                }
            }
        }

        // 页面级重置：作用于本页全部设置（工时休息 + 喝水提醒 + 每日目标）
        HStack {
            Button(action: { showingRestoreDefaultsConfirmation = true }) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                    Text(I18n.localized("settings_restore_defaults", language: state.language))
                        .font(.system(size: 12))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(I18n.localized("settings_restore_defaults", language: state.language))
            Spacer()
        }
        .padding(.horizontal, 12)
        }
        .animation(.easeInOut(duration: 0.2), value: state.enableRestReminder)
        .alert(I18n.localized("settings_restore_defaults_confirm_title", language: state.language),
               isPresented: $showingRestoreDefaultsConfirmation) {
            Button(I18n.localized("keydrop_cancel_btn", language: state.language), role: .cancel) { }
            Button(I18n.localized("settings_restore_defaults", language: state.language), role: .destructive) {
                state.resetIntervalsToDefaults()
            }
        } message: {
            Text(I18n.localized("settings_restore_defaults_confirm_message", language: state.language))
        }
    }

    @ViewBuilder
    private var behaviorCards: some View {
        // 分组 1：宠物
        SettingsGroup(I18n.localized("settings_subtab_pet", language: state.language)) {
            petSelectionGrid
                .padding(12)
        }

        // 分组 2：性格
        SettingsGroup(I18n.localized("settings_subtab_personality", language: state.language)) {
            SettingsRow(I18n.localized("settings_personality", language: state.language),
                        description: I18n.localized("settings_personality_desc", language: state.language)) {
                Picker("", selection: $state.selectedPersonality) {
                    Text(I18n.localized("settings_personality_gentle", language: state.language)).tag(PetPersonality.gentle)
                    Text(I18n.localized("settings_personality_strict", language: state.language)).tag(PetPersonality.strict)
                    Text(I18n.localized("settings_personality_tsundere", language: state.language)).tag(PetPersonality.tsundere)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }

        // 分组 3：交互
        SettingsGroup(I18n.localized("settings_subtab_interactions", language: state.language)) {
            SettingsRow(I18n.localized("settings_cursor_chasing", language: state.language),
                        description: I18n.localized("settings_cursor_chasing_desc", language: state.language)) {
                Toggle("", isOn: $state.enableCursorChasing)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            SettingsRowDivider()
            SettingsRow(I18n.localized("settings_global_scold", language: state.language),
                        description: I18n.localized("settings_global_scold_desc", language: state.language)) {
                Toggle("", isOn: globalScoldBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            SettingsRowDivider()
            SettingsRow(I18n.localized("settings_preview_title", language: state.language),
                        description: I18n.localizedFormat("settings_preview_desc", language: state.language, I18n.localized(state.selectedPet.localizationKey, language: state.language))) {
                previewButtons
            }
        }
    }

    @ViewBuilder
    private var generalCards: some View {
        SettingsGroup {
            SettingsRow(I18n.localized("settings_language", language: state.language)) {
                Picker("", selection: $state.language) {
                    ForEach(AppState.AppLanguage.allCases) { lang in
                        Text(lang.displayName(currentLanguage: state.language)).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            SettingsRowDivider()
            SettingsRow(I18n.localized("settings_appearance", language: state.language)) {
                Picker("", selection: $state.appearanceMode) {
                    ForEach(AppState.AppearanceMode.allCases) { mode in
                        Text(mode.displayName(currentLanguage: state.language)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            SettingsRowDivider()
            SettingsRow(I18n.localized("settings_launch_at_login", language: state.language),
                        description: I18n.localized("settings_launch_at_login_desc", language: state.language)) {
                Toggle("", isOn: Binding(
                    get: { launchManager.isLaunchAtLoginEnabled },
                    set: { launchManager.toggleLaunchAtLogin(enabled: $0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            SettingsRowDivider()
            SettingsRow(I18n.localized("settings_classic_tray_icon", language: state.language),
                        description: I18n.localized("settings_classic_tray_icon_desc", language: state.language)) {
                Toggle("", isOn: $state.useClassicTrayIcon)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            SettingsRowDivider()
            SettingsRow(I18n.localized("settings_system_monitor_card_title", language: state.language),
                        description: I18n.localized("settings_system_monitor_card_desc", language: state.language)) {
                Toggle("", isOn: $showSystemMonitorCard)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
        }
        // 语言切换时整组重建：segmented Picker 桥接 NSSegmentedControl，
        // 标签变短时段宽不收缩，会把行布局卡坏、挤掉行标题（如 en → 跟随系统）
        .id(state.language)
    }

    @ViewBuilder
    private var powerCards: some View {
        SettingsGroup {
            SettingsRow(I18n.localized("power_clamshell_title", language: state.language),
                        description: I18n.localized("power_clamshell_desc", language: state.language)) {
                Toggle("", isOn: $power.clamshellPreferred)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(power.clamshellSetupInProgress)
            }

            if power.clamshellSetupInProgress || power.clamshellSetupFailed || power.clamshellActive {
                SettingsRowDivider()
                HStack(alignment: .center, spacing: 6) {
                    if power.clamshellSetupInProgress {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: power.clamshellSetupFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(power.clamshellSetupFailed ? .red : .orange)
                            .font(.system(size: 11))
                    }
                    Text(power.clamshellStatusCaption(language: state.language))
                        .font(.system(size: 11))
                        .foregroundStyle(power.clamshellSetupFailed ? .red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            SettingsRowDivider()
            SettingsRow(I18n.localized("power_dim_lid_title", language: state.language),
                        description: I18n.localized("power_dim_lid_desc", language: state.language)) {
                Toggle("", isOn: $power.dimScreenOnLidClose)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            SettingsRowDivider()
            PresetValueRow(title: I18n.localized("power_battery_title", language: state.language),
                           description: I18n.localized("power_battery_desc", language: state.language),
                           value: $batteryProtectionThreshold,
                           preset: .batteryThreshold,
                           unitKey: "unit_percent",
                           zeroLabelKey: "power_battery_off",
                           language: state.language)
        }
    }

    @ViewBuilder
    private var aboutCards: some View {
        VStack(spacing: 8) {
            if let appIcon = NSImage(named: "AppIcon") {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 80, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Text("MeowOut")
                .font(.title2)
                .bold()
            Text("\(I18n.localizedFormat("settings_version", language: state.language, Bundle.main.appVersion)) (\(currentGitCommit))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(I18n.localized("settings_about_description", language: state.language))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)

        SettingsGroup(I18n.localized("settings_check_updates", language: state.language)) {
            updateContent
                .padding(12)
        }
    }

    @ViewBuilder
    private var updateContent: some View {
        let checker = UpdateChecker.shared
        VStack(alignment: .leading, spacing: 12) {
            if let lastChecked = checker.lastCheckedAt {
                Text(I18n.localizedFormat("settings_update_last_checked", language: state.language, lastCheckedFormatter.string(from: lastChecked)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            switch checker.status {
                case .checking:
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(I18n.localized("settings_update_checking", language: state.language))
                            .font(.caption)
                    }
                case .downloading(let progress):
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: progress)
                            .tint(.blue)
                        Text(I18n.localizedFormat("settings_update_downloading", language: state.language, Int64(progress * 100)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case .available(let version, let notes, _):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(I18n.localizedFormat("settings_update_available", language: state.language, version))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.blue)
                        
                        if !notes.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ScrollView {
                                    MarkdownReleaseNotesView(text: notes)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 140)
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.06))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.secondary.opacity(0.1), lineWidth: 1)
                            )
                        }

                        Button(action: {
                            Task { await checker.downloadAndInstall(language: state.language) }
                        }) {
                            Text(I18n.localized("settings_update_download_install", language: state.language))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.blue)
                                .cornerRadius(8)
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                case .readyToInstall(let version, _):
                    VStack(alignment: .leading, spacing: 8) {
                        Button(action: {
                            Task { await checker.downloadAndInstall(language: state.language) } // Re-triggers install logic
                        }) {
                            Text("v\(version) \(I18n.localized("settings_update_download_install", language: state.language))")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.green)
                                .cornerRadius(8)
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                case .idle:
                    HStack {
                        if checker.lastCheckedAt != nil {
                            Text(I18n.localized("settings_update_up_to_date", language: state.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        checkButton
                    }
                case .error(let error):
                    HStack {
                        Text(error.localizedDescription(language: state.language))
                            .font(.caption)
                            .foregroundStyle(.red)
                        Spacer()
                        checkButton
                    }
                }
        }
    }

    private var lastCheckedFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }

    @ViewBuilder
    private var checkButton: some View {
        Button(action: {
            Task { await UpdateChecker.shared.check() }
        }) {
            Text(I18n.localized("settings_check_updates", language: state.language))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.accentColor.opacity(0.1))
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var petSelectionGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 70, maximum: 70), spacing: 16)],
            alignment: .leading,
            spacing: 16
        ) {
            ForEach(AppState.PetType.allCases) { pet in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        state.selectedPet = pet
                    }
                } label: {
                    VStack {
                        ZStack(alignment: .top) {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(state.selectedPet == pet ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1))
                                .frame(width: 70, height: 70)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(state.selectedPet == pet ? Color.accentColor : Color.clear, lineWidth: 2)
                                )

                            Group {
                                switch pet {
                                case .clawd: ClawdView(pose: .rest, height: 36)
                                case .panda: PandaView(pose: .rest, height: 36)
                                case .pika: PikaView(pose: .rest, height: 36)
                                }
                            }
                            .padding(.top, 12)
                        }

                        Text(I18n.localized(pet.localizationKey, language: state.language))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(state.selectedPet == pet ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(I18n.localized(pet.localizationKey, language: state.language))
                .accessibilityAddTraits(state.selectedPet == pet ? .isSelected : [])
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
    }

    private var globalScoldBinding: Binding<Bool> {
        Binding(
            get: { state.enableGlobalKeyboardScold && accessibilityStatus },
            set: { newValue in
                if newValue {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    let trusted = AXIsProcessTrustedWithOptions(options)
                    accessibilityStatus = trusted
                    if trusted {
                        state.enableGlobalKeyboardScold = true
                        isAwaitingAccessibility = false
                    } else {
                        state.enableGlobalKeyboardScold = false
                        isAwaitingAccessibility = true
                        history.push(.tab("permissions"))
                    }
                } else {
                    state.enableGlobalKeyboardScold = false
                    isAwaitingAccessibility = false
                }
            }
        )
    }

    @ViewBuilder
    private var permissionsCards: some View {
        SettingsGroup {
            SettingsRow(I18n.localized("accessibility_card_title", language: state.language),
                        description: I18n.localized("accessibility_card_desc", language: state.language)) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(accessibilityStatus ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(accessibilityStatus
                         ? I18n.localized("accessibility_status_granted", language: state.language)
                         : I18n.localized("accessibility_status_denied", language: state.language))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(accessibilityStatus ? .green : .red)
                }
            }

            if !accessibilityStatus {
                SettingsRowDivider()
                Button(action: {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    Text(I18n.localized("accessibility_auth_btn", language: state.language))
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
    }

    @ViewBuilder
    private var previewButtons: some View {
        HStack(spacing: 8) {
            if state.isPreviewing {
                Button(action: {
                    CatOverlayController.shared.stopPreview()
                }) {
                    Text(I18n.localized("settings_preview_stop", language: state.language))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(8)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            } else {
                Button(action: {
                    CatOverlayController.shared.previewAlerting()
                }) {
                    Text(I18n.localized("settings_preview_alerting", language: state.language))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.1))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)

                Button(action: {
                    CatOverlayController.shared.previewResting()
                }) {
                    Text(I18n.localized("settings_preview_resting", language: state.language))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.1))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct MarkdownReleaseNotesView: View {
    let text: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(text.components(separatedBy: .newlines).enumerated()), id: \.offset) { _, line in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    EmptyView()
                } else if trimmed.hasPrefix("### ") {
                    Text(LocalizedStringKey(String(trimmed.dropFirst(4))))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.primary)
                        .padding(.top, 4)
                } else if trimmed.hasPrefix("## ") {
                    Text(LocalizedStringKey(String(trimmed.dropFirst(3))))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                        .padding(.top, 6)
                } else if trimmed.hasPrefix("# ") {
                    Text(LocalizedStringKey(String(trimmed.dropFirst(2))))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .padding(.top, 8)
                } else if trimmed.hasPrefix("- ") {
                    HStack(alignment: .top, spacing: 4) {
                        Text("•")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(LocalizedStringKey(String(trimmed.dropFirst(2))))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else if trimmed.hasPrefix("* ") && !trimmed.hasSuffix(" *") {
                    HStack(alignment: .top, spacing: 4) {
                        Text("•")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(LocalizedStringKey(String(trimmed.dropFirst(2))))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(LocalizedStringKey(trimmed))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }
            }
        }
    }
}
