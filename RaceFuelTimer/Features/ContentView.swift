import SwiftUI

struct EditablePlan: Equatable {
    static let defaultMessage = "補給の時間です"
    var isReminderEnabled: Bool
    var intervalMinutes: Int
    var notificationEndMinutes: Int
    var notificationMessage: String
    var additionalSettings: [ReminderKind: ReminderSetting]

    init(savedPlan: SavedPlan) {
        let setting = savedPlan.fuel.isEnabled && !savedPlan.hydration.isEnabled
            ? savedPlan.fuel
            : savedPlan.hydration
        additionalSettings = savedPlan.additionalSettings
        isReminderEnabled = setting.isEnabled
        intervalMinutes = Self.normalizedInterval(setting.repeatIntervalMinutes)
        notificationEndMinutes = setting.isEnabled
            ? Self.normalizedEnd(savedPlan.notificationEndMinutes, intervalMinutes: intervalMinutes)
            : (ReminderPlan.allowedNotificationEndMinutes.contains(savedPlan.notificationEndMinutes) && savedPlan.notificationEndMinutes.isMultiple(of: 30) ? savedPlan.notificationEndMinutes : 240)
        let message = setting.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        notificationMessage = message.isEmpty ? Self.defaultMessage : message
    }

    init() {
        additionalSettings = [.gel: .init(isEnabled: true, firstReminderMinutes: 20, repeatIntervalMinutes: 20)]
        isReminderEnabled = false
        intervalMinutes = 20
        notificationEndMinutes = 240
        notificationMessage = Self.defaultMessage
    }

    static func normalizedInterval(_ value: Int?) -> Int {
        guard let value, ReminderPlan.allowedReminderMinutes.contains(value), value.isMultiple(of: 10) else { return 20 }
        return value
    }

    static func normalizedEnd(_ value: Int, intervalMinutes: Int) -> Int {
        let options = notificationEndOptions(intervalMinutes: intervalMinutes)
        return options.contains(value) ? value : options.first ?? 240
    }

    static func sharedNotificationEndOptions(legacyEnabled: Bool, intervalMinutes: Int) -> [Int] {
        if legacyEnabled { return notificationEndOptions(intervalMinutes: intervalMinutes) }
        return Array(stride(from: 30, through: 1440, by: 30))
    }

    static func notificationEndOptions(intervalMinutes: Int) -> [Int] {
        Array(stride(from: 30, through: 1440, by: 30)).filter {
            $0 >= intervalMinutes && $0 / intervalMinutes <= ReminderPlan.maximumScheduledReminders
        }
    }
}

private struct NotificationSettingsDraft: Equatable {
    var editablePlan: EditablePlan
    var shouldUseNotifications: Bool
    var hasChosenNotificationUsage: Bool
    var shouldResetPersistedPlan = false
}

struct ContentView: View {
    private static let quickIntervals = [10, 20, 30, 40]
    private static let quickEndMinutes = [120, 240, 360, 480]

    let onStart: (ReminderPlan, Bool) -> Void
    @Binding private var showsEarlyFuelingNote: Bool
    private let planStore: ReminderPlanStore
    @State private var editablePlan: EditablePlan
    @State private var notificationSettingsDraft = NotificationSettingsDraft(
        editablePlan: .init(),
        shouldUseNotifications: true,
        hasChosenNotificationUsage: false
    )
    @State private var didRecoverSavedPlan: Bool
    @State private var isNotificationSettingsPresented = false
    @State private var isNotificationExplanationPresented = false
    @State private var isSafetyInformationPresented = false
    @State private var isPrivacyInformationPresented = false
    @State private var shouldSkipNextPlanSave = false
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("hasChosenNotificationUsage") private var hasChosenNotificationUsage = false
    @AppStorage("shouldUseNotifications") private var shouldUseNotifications = true

    init(showsEarlyFuelingNote: Binding<Bool>, planStore: ReminderPlanStore = .init(), onStart: @escaping (ReminderPlan, Bool) -> Void) {
        _showsEarlyFuelingNote = showsEarlyFuelingNote
        self.onStart = onStart
        self.planStore = planStore
        let result = planStore.loadWithRecoveryStatus()
        _editablePlan = State(initialValue: result.plan.map(EditablePlan.init(savedPlan:)) ?? .init())
        _didRecoverSavedPlan = State(initialValue: result.didRecover)
    }

    private var plan: ReminderPlan {
        plan(for: editablePlan)
    }

    private func plan(for editablePlan: EditablePlan) -> ReminderPlan {
        ReminderPlan(
            hydration: .init(
                isEnabled: editablePlan.isReminderEnabled,
                firstReminderMinutes: editablePlan.intervalMinutes,
                repeatIntervalMinutes: editablePlan.intervalMinutes,
                displayName: notificationMessage(for: editablePlan)
            ),
            fuel: .init(isEnabled: false),
            notificationEndMinutes: editablePlan.notificationEndMinutes,
            additionalSettings: editablePlan.additionalSettings
        )
    }

    private var notificationMessage: String {
        notificationMessage(for: editablePlan)
    }

    private var notificationEndOptions: [Int] {
        EditablePlan.notificationEndOptions(intervalMinutes: editablePlan.intervalMinutes)
    }

    private var quickNotificationEndOptions: [Int] {
        Self.quickEndMinutes.filter(notificationEndOptions.contains)
    }

    private var savedPlan: SavedPlan? {
        SavedPlan(selectedDistanceKilometers: 10, hydration: plan.hydration, fuel: plan.fuel, notificationEndMinutes: plan.notificationEndMinutes, additionalSettings: plan.additionalSettings)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("補給タイマー").font(.largeTitle.bold())
                    Text("補給ペースと、通知を止める予定を選んで始めよう。").foregroundStyle(.secondary)
                }

                GroupBox("種類別の補給リマインド") {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach([ReminderKind.gel, .minerals, .caffeine], id: \.self) { kind in
                            Toggle(kind.defaultDisplayName, isOn: Binding(
                                get: { editablePlan.additionalSettings[kind]?.isEnabled ?? false },
                                set: { enabled in
                                    let interval = editablePlan.additionalSettings[kind]?.repeatIntervalMinutes ?? 20
                                    editablePlan.additionalSettings[kind] = .init(isEnabled: enabled, firstReminderMinutes: interval, repeatIntervalMinutes: interval)
                                }
                            ))
                            if editablePlan.additionalSettings[kind]?.isEnabled == true {
                                Picker("通知間隔", selection: Binding(
                                    get: { editablePlan.additionalSettings[kind]?.repeatIntervalMinutes ?? 20 },
                                    set: { interval in editablePlan.additionalSettings[kind] = .init(isEnabled: true, firstReminderMinutes: interval, repeatIntervalMinutes: interval) }
                                )) {
                                    ForEach(Array(stride(from: 10, through: 240, by: 10)), id: \.self) { Text("\($0)分ごと").tag($0) }
                                }
                            }
                        }
                        Picker("通知を止める予定", selection: $editablePlan.notificationEndMinutes) {
                            ForEach(EditablePlan.sharedNotificationEndOptions(legacyEnabled: editablePlan.isReminderEnabled, intervalMinutes: editablePlan.intervalMinutes), id: \.self) { Text("\(formattedDuration($0))後").tag($0) }
                        }
                        if let error = plan.validationErrors().first {
                            Text(error.message).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }
                GroupBox("これまでの補給リマインド") {
                    VStack(alignment: .leading, spacing: 16) {
                        Toggle("補給を通知する", isOn: $editablePlan.isReminderEnabled)
                        if editablePlan.isReminderEnabled {
                            Text("どのくらいの間隔で知らせる？").font(.subheadline.weight(.medium))
                            quickChoiceRow(values: Self.quickIntervals, selected: editablePlan.intervalMinutes, title: { "\($0)分" }, onSelect: selectInterval)
                            Text("いつまで知らせる？").font(.subheadline.weight(.medium))
                            quickChoiceRow(values: quickNotificationEndOptions, selected: editablePlan.notificationEndMinutes, title: formattedDuration, onSelect: selectNotificationEnd)
                            Text(notificationSummary).font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("従来の補給通知はオフです。").font(.footnote).foregroundStyle(.secondary)
                        }
                        Button {
                            presentNotificationSettings()
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("通知を調整")
                                    Text("間隔・終了予定・メッセージを細かく指定").font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: "slider.horizontal.3") }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                GroupBox {
                    Toggle("走行中に補給の確認メモを表示", isOn: $showsEarlyFuelingNote)
                }

                if didRecoverSavedPlan {
                    Label("保存した設定を新しい初期値へ戻しました。", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.orange)
                }
                Text("通知は目安です。体調や補給計画に合わせて設定してください。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            Button("このプランで開始") { startPlan() }
                .disabled(!plan.validationErrors().isEmpty)
                .buttonStyle(.borderedProminent).frame(maxWidth: .infinity).padding().background(.bar)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("情報", systemImage: "info.circle") {
                    Button("安全上の注意") { isSafetyInformationPresented = true }
                    Button("プライバシーとサポート") { isPrivacyInformationPresented = true }
                }
            }
        }
        .onChange(of: editablePlan.isReminderEnabled) { _, enabled in
            if enabled && !notificationEndOptions.contains(editablePlan.notificationEndMinutes) {
                editablePlan.notificationEndMinutes = EditablePlan.normalizedEnd(
                    editablePlan.notificationEndMinutes, intervalMinutes: editablePlan.intervalMinutes
                )
            }
        }
        .onChange(of: editablePlan.intervalMinutes) { _, _ in
            if !notificationEndOptions.contains(editablePlan.notificationEndMinutes) {
                editablePlan.notificationEndMinutes = notificationEndOptions.first ?? 240
            }
        }
        .onChange(of: savedPlan) { _, savedPlan in
            if shouldSkipNextPlanSave {
                shouldSkipNextPlanSave = false
            } else if let savedPlan {
                planStore.save(savedPlan)
            }
        }
        .onAppear { isSafetyInformationPresented = !hasCompletedOnboarding }
        .alert("通知を使って開始しますか？", isPresented: $isNotificationExplanationPresented) {
            Button("通知なしで開始", role: .cancel) { hasChosenNotificationUsage = true; shouldUseNotifications = false; onStart(plan, false) }
            Button("通知を許可") { hasChosenNotificationUsage = true; shouldUseNotifications = true; onStart(plan, true) }
        } message: { Text("補給の予定をローカル通知でお知らせします。") }
        .sheet(isPresented: $isSafetyInformationPresented) {
            SafetyInformationView(isOnboarding: !hasCompletedOnboarding, onCompleteOnboarding: {
                hasCompletedOnboarding = true
                isSafetyInformationPresented = false
            })
        }
        .sheet(isPresented: $isPrivacyInformationPresented) { PrivacyInformationView() }
        .sheet(isPresented: $isNotificationSettingsPresented) {
            NavigationStack {
                NotificationSettingsEditor(
                    draft: $notificationSettingsDraft,
                    formattedDuration: formattedDuration,
                    notificationSummary: notificationSummary(for:),
                    notificationMessage: notificationMessage(for:)
                )
                    .navigationTitle("通知を調整").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("キャンセル") { isNotificationSettingsPresented = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完了") { applyNotificationSettings() }
                        }
                    }
            }
        }
    }

    private var notificationSummary: String {
        notificationSummary(for: editablePlan)
    }

    private func notificationSummary(for editablePlan: EditablePlan) -> String {
        "開始\(editablePlan.intervalMinutes)分後から\(editablePlan.intervalMinutes)分ごと。\(formattedDuration(editablePlan.notificationEndMinutes))後に通知を止めます。"
    }

    private func quickChoiceRow(values: [Int], selected: Int, title: @escaping (Int) -> String, onSelect: @escaping (Int) -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                quickChoiceButtons(values: values, selected: selected, title: title, onSelect: onSelect)
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 8) {
                quickChoiceButtons(values: values, selected: selected, title: title, onSelect: onSelect)
            }
        }
    }

    private func quickChoiceButtons(values: [Int], selected: Int, title: @escaping (Int) -> String, onSelect: @escaping (Int) -> Void) -> some View {
        ForEach(values, id: \.self) { value in
            if value == selected {
                Button(title(value)) { onSelect(value) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityAddTraits(.isSelected)
            } else {
                Button(title(value)) { onSelect(value) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func selectInterval(_ minutes: Int) { editablePlan.intervalMinutes = minutes }
    private func selectNotificationEnd(_ minutes: Int) { editablePlan.notificationEndMinutes = minutes }

    private func presentNotificationSettings() {
        notificationSettingsDraft = .init(
            editablePlan: editablePlan,
            shouldUseNotifications: shouldUseNotifications,
            hasChosenNotificationUsage: hasChosenNotificationUsage
        )
        isNotificationSettingsPresented = true
    }

    private func applyNotificationSettings() {
        let persistedPlanChanged = plan != plan(for: notificationSettingsDraft.editablePlan)
        let shouldResetPersistedPlan = notificationSettingsDraft.shouldResetPersistedPlan
            && notificationSettingsDraft.editablePlan == .init()
        if shouldResetPersistedPlan {
            planStore.reset()
            shouldSkipNextPlanSave = persistedPlanChanged
        }
        editablePlan = notificationSettingsDraft.editablePlan
        shouldUseNotifications = notificationSettingsDraft.shouldUseNotifications
        hasChosenNotificationUsage = notificationSettingsDraft.hasChosenNotificationUsage
        didRecoverSavedPlan = false
        isNotificationSettingsPresented = false
    }

    private func notificationMessage(for editablePlan: EditablePlan) -> String {
        let message = editablePlan.notificationMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? EditablePlan.defaultMessage : message
    }

    private func formattedDuration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remaining = minutes % 60
        if remaining == 0 { return "\(hours)時間" }
        if hours == 0 { return "\(remaining)分" }
        return "\(hours)時間\(remaining)分"
    }

    private func startPlan() {
        guard plan.validationErrors().isEmpty else { return }
        guard editablePlan.isReminderEnabled || editablePlan.additionalSettings.values.contains(where: \.isEnabled) else {
            onStart(plan, false)
            return
        }
        if hasChosenNotificationUsage {
            onStart(plan, shouldUseNotifications)
        } else {
            isNotificationExplanationPresented = true
        }
    }
}

// シート自身がBindingを監視し、選択欄と派生テキストを同じドラフトから描画する。
private struct NotificationSettingsEditor: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var draft: NotificationSettingsDraft
    let formattedDuration: (Int) -> String
    let notificationSummary: (EditablePlan) -> String
    let notificationMessage: (EditablePlan) -> String
    @State private var isResetConfirmationPresented = false

    private var draftNotificationEndOptions: [Int] {
        EditablePlan.notificationEndOptions(intervalMinutes: draft.editablePlan.intervalMinutes)
    }

    var body: some View {
        Form {
            Section("通知のタイミング") {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading) {
                        Text("通知間隔").accessibilityHidden(true)
                        intervalPicker.labelsHidden()
                    }
                    VStack(alignment: .leading) {
                        Text("通知を止める予定").accessibilityHidden(true)
                        endPicker.labelsHidden()
                    }
                } else {
                    intervalPicker
                    endPicker
                }
                Text(notificationSummary(draft.editablePlan)).font(.footnote).foregroundStyle(.secondary)
            }
            Section("通知メッセージ") {
                TextField("補給の時間です", text: $draft.editablePlan.notificationMessage)
                    .onChange(of: draft.editablePlan.notificationMessage) { _, message in
                        draft.editablePlan.notificationMessage = String(message.prefix(30))
                    }
                Text("通知に表示する短いメッセージです。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("通知プレビュー") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ランの足あと").font(.subheadline.weight(.semibold))
                    Text(notificationMessage(draft.editablePlan))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("通知プレビュー。ランの足あと。\(notificationMessage(draft.editablePlan))")
            }
            Section {
                Toggle("画面外でも補給を知らせる", isOn: Binding(get: { draft.shouldUseNotifications }, set: {
                    draft.shouldUseNotifications = $0
                    draft.hasChosenNotificationUsage = true
                }))
                Text("オンにすると、ロック中や他のアプリ使用中にも通知を表示します。オフでもタイマー画面で次の予定を確認できます。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("設定を初期化", role: .destructive) { isResetConfirmationPresented = true }
            }
            Section {
                Link("大会の補給計画を立てる → Running Race Mate", destination: URL(string: "https://apps.apple.com/jp/app/running-race-mate/id6790132508")!)
            }
        }
        .onChange(of: draft.editablePlan.intervalMinutes) { _, _ in
            if !draftNotificationEndOptions.contains(draft.editablePlan.notificationEndMinutes) {
                draft.editablePlan.notificationEndMinutes = draftNotificationEndOptions.first ?? 240
            }
        }
        .confirmationDialog("設定を初期化しますか？", isPresented: $isResetConfirmationPresented) {
            Button("初期化", role: .destructive) {
                draft.editablePlan = .init()
                draft.shouldResetPersistedPlan = true
            }
        } message: { Text("補給リマインドの設定を初期値へ戻します。") }
    }

    private var intervalPicker: some View {
        Picker("通知間隔", selection: $draft.editablePlan.intervalMinutes) {
            ForEach(Array(stride(from: 10, through: 240, by: 10)), id: \.self) { Text("\($0)分ごと").tag($0) }
        }
    }

    private var endPicker: some View {
        Picker("通知を止める予定", selection: $draft.editablePlan.notificationEndMinutes) {
            ForEach(draftNotificationEndOptions, id: \.self) { Text("\(formattedDuration($0))後").tag($0) }
        }
    }
}


struct SessionHistoryView: View {
    private let store = SessionHistoryStore()
    @State private var entries: [SessionHistoryEntry] = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
                Button("再読み込み", action: reload)
            } else {
                if let weekly = WeeklyHistorySummary(entries: entries, now: .now, calendar: .current) {
                    Section("今週の振り返り") {
                        if weekly.runCount == 0 {
                            Text("今週の記録はありません。")
                        } else {
                            LabeledContent("ラン", value: "\(weekly.runCount)回")
                            LabeledContent("経過時間", value: Duration.seconds(weekly.elapsedSeconds).formatted(.time(pattern: .hourMinuteSecond)))
                            LabeledContent("到来した予定", value: "\(weekly.dueCount)回")
                            LabeledContent("摂った", value: "\(weekly.takenCount)回")
                            LabeledContent("スキップ", value: "\(weekly.skippedCount)回")
                            LabeledContent("到来済み・未記録", value: "\(weekly.unrecordedCount)回")
                            LabeledContent("先行記録", value: "\(weekly.earlyRecordCount)回")
                            Text("摂った・スキップには、未到来の予定への先行記録を含む場合があります。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Text("このアプリで終了・保存したランを開始した週に集計します。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if entries.isEmpty {
                    Text("保存されたランはありません。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        NavigationLink {
                            SessionHistoryDetailView(entry: entry, onDelete: { delete(entry) })
                        } label: {
                            VStack(alignment: .leading) {
                                Text(entry.startedAt.formatted(date: .abbreviated, time: .shortened))
                                Text(Duration.seconds(entry.summary.elapsedSeconds).formatted(.time(pattern: .hourMinuteSecond)))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .modifier(AdaptiveLabeledContent())
        .navigationTitle("ランの履歴")
        .onAppear(perform: reload)
    }

    private func reload() {
        do { entries = try store.load(); errorMessage = nil }
        catch { errorMessage = "履歴を読み込めませんでした。データは変更していません。" }
    }

    private func delete(_ entry: SessionHistoryEntry) -> Bool {
        do { try store.delete(id: entry.id); reload(); return true }
        catch { return false }
    }
}

private struct SessionHistoryDetailView: View {
    let entry: SessionHistoryEntry
    let onDelete: () -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var deleteFailed = false

    var body: some View {
        List {
            Section("ラン") {
                LabeledContent("開始", value: entry.startedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("終了", value: entry.endedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("経過時間", value: Duration.seconds(entry.summary.elapsedSeconds).formatted(.time(pattern: .hourMinuteSecond)))
                LabeledContent("到来した予定", value: "\(entry.summary.dueCount)回")
                LabeledContent("摂った", value: "\(entry.summary.takenCount)回")
                LabeledContent("スキップ", value: "\(entry.summary.skippedCount)回")
                LabeledContent("到来済み・未記録", value: "\(entry.summary.unrecordedCount)回")
                if entry.summary.earlyRecordCount > 0 {
                    Text("摂った・スキップには未到来の予定への先行記録\(entry.summary.earlyRecordCount)回を含みます。")
                        .font(.footnote)
                }
            }
            Section("補給記録") {
                if entry.records.isEmpty { Text("記録はありません。") }
                ForEach(entry.records, id: \.reminderID) { record in
                    LabeledContent(record.result == .taken ? "摂った" : "スキップ",
                                   value: record.recordedAt.formatted(date: .omitted, time: .shortened))
                }
            }
            Section {
                Button("この履歴を削除", role: .destructive) { confirmDelete = true }
            }
        }
        .modifier(AdaptiveLabeledContent())
        .navigationTitle("ランの詳細")
        .confirmationDialog("この履歴を削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive) { if onDelete() { dismiss() } else { deleteFailed = true } }
        }
        .alert("履歴を削除できませんでした", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        } message: { Text("時間をおいてもう一度お試しください。") }
    }
}
