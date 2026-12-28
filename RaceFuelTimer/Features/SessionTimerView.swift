import SwiftUI

struct SessionTimerView: View {
    let session: Session
    let notificationAuthorization: LocalNotificationAuthorization
    let liveActivityUnavailable: Bool
    let showsEarlyFuelingNote: Bool
    let onSessionChange: (Session) -> Void
    let onRecord: (String, IntakeResult) -> Void
    let onPause: () -> Void
    let onResume: (Session) -> Void
    let onEnd: (Session) -> Void

    @State private var isEndConfirmationPresented = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsedSeconds = session.elapsedSeconds(at: context.date)
            let nextReminders = ReminderKind.allCases.compactMap { kind in
                session.nextReminder(for: kind, at: context.date).map { (kind, $0) }
            }

            ScrollView {
                VStack(spacing: 28) {
                    Text(session.state == .paused ? "一時停止中" : "実行中")
                        .font(.headline)
                        .foregroundStyle(session.state == .paused ? .orange : .green)
                        .accessibilityLabel("セッションの状態：\(session.state == .paused ? "一時停止中" : "実行中")")

                    VStack(spacing: 8) {
                        Text("経過時間")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text(formattedTime(elapsedSeconds))
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .accessibilityLabel("経過時間 \(formattedTime(elapsedSeconds))")
                    }

                    nextReminderSection(nextReminders, at: context.date)

                    if showsEarlyFuelingNote {
                        GroupBox("前半を飛ばしすぎたと感じたら") {
                            Text("早めに、ジェルや塩分・ミネラルの補給予定を確認しましょう。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    recordingSection(at: context.date)

                    notificationStatusSection

                    GroupBox("ロック画面の表示") {
                        VStack(alignment: .leading, spacing: 8) {
                            if liveActivityUnavailable {
                                Text("ロック画面に表示できません。アプリ内のタイマーは継続しています。")
                                    .font(.footnote)
                            }
                            Text("補給予定は更新時点の内容です。予定時刻を過ぎたら、アプリを開いて最新の予定を確認してください。")
                            Text("ロック画面の更新は開始から最長8時間です。更新終了後やアプリの完全終了後も表示が残る場合があり、次の起動時に削除します。")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("画面のロックを解除したときや、別のアプリからこのアプリに切り替えたときも、経過時間は正しく表示されます。アプリを完全に終了すると、このランのタイマーは続きから再開できません。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Spacer(minLength: 12)

                    Button(session.state == .paused ? "再開" : "一時停止") {
                        var updatedSession = session
                        if session.state == .paused {
                            if updatedSession.resume(at: .now) {
                                onSessionChange(updatedSession)
                                onResume(updatedSession)
                            }
                        } else {
                            updatedSession.pause(at: .now)
                            onSessionChange(updatedSession)
                            onPause()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .accessibilityHint(session.state == .paused ? "タイマーと予定を再開します" : "タイマーと予定を止めます")

                    Button("終了", role: .destructive) {
                        isEndConfirmationPresented = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .accessibilityHint("タイマーを終了し、今回のサマリを表示します。終了後は再開できません")
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .contentMargins(.vertical, 16, for: .scrollContent)
        }
        .navigationTitle("ランニング中")
        .navigationBarTitleDisplayMode(.inline)
        .alert("セッションを終了しますか？", isPresented: $isEndConfirmationPresented) {
            Button("キャンセル", role: .cancel) {}
            Button("終了", role: .destructive) {
                var endedSession = session
                endedSession.end(at: .now)
                onEnd(endedSession)
            }
        } message: {
            Text("タイマーを終了します。この操作は取り消せません。")
        }
    }

    @ViewBuilder
    private func recordingSection(at date: Date) -> some View {
        GroupBox("補給の記録") {
            let targets = ReminderKind.allCases.compactMap { kind in
                session.recordingTarget(at: date, kind: kind).map { (kind, $0) }
            }
            if targets.isEmpty {
                Text("記録できる予定はありません。")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(targets, id: \.0) { kind, target in
                        VStack(alignment: .leading, spacing: 12) {
                            Text("\(kind.defaultDisplayName)：開始から \(target.trigger.minutes) 分の予定")
                                .font(.headline)
                            Text(target.trigger.minutes <= session.elapsedMinutes(at: date)
                                 ? "到来済みで未記録の予定です。" : "次回の予定を先に記録できます。")
                                .font(.footnote).foregroundStyle(.secondary)
                            ViewThatFits(in: .horizontal) {
                                HStack { recordingButtons(for: target.identifier) }
                                    .fixedSize(horizontal: true, vertical: false)
                                VStack(alignment: .leading) { recordingButtons(for: target.identifier) }
                            }
                            .controlSize(.large)
                            .disabled(session.state != .running)
                            if session.state == .paused {
                                Text("記録するにはタイマーを再開してください。")
                                    .font(.footnote)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func recordingButtons(for identifier: String) -> some View {
        Button("摂った") { onRecord(identifier, .taken) }
            .buttonStyle(.borderedProminent)
        Button("スキップ") { onRecord(identifier, .skipped) }
            .buttonStyle(.bordered)
    }

    @ViewBuilder
    private var notificationStatusSection: some View {
        switch notificationAuthorization {
        case .denied:
            GroupBox("通知がオフです") {
                Text("タイマーと画面上の次回予定は使えます。通知を受け取るには、iPhoneの「設定」>「通知」>「ランの足あと」で許可してから、次回のセッションを開始してください。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        case .unavailable:
            GroupBox("通知を予約できませんでした") {
                Text("タイマーと画面上の次回予定は継続しています。iPhoneの通知設定を確認してから、次回のセッションを開始してください。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        case .notRequested, .authorized:
            EmptyView()
        }
    }

    @ViewBuilder
    private func nextReminderSection(_ reminders: [(ReminderKind, ScheduledReminder)], at date: Date) -> some View {
        GroupBox("次の予定") {
            if reminders.isEmpty {
                Text("未記録の次回予定はありません。予定をすべて過ぎたか、記録済み、または予定を設定していません。")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("未記録の次回予定はありません。予定をすべて過ぎたか、記録済み、または予定を設定していません")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(reminders, id: \.0) { kind, reminder in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.displayNames[kind] ?? kind.defaultDisplayName)
                                .font(.title2.bold())
                            Text("開始から \(reminder.trigger.minutes) 分")
                            Text("あと \(remainingTime(until: reminder, at: date))")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func remainingTime(until reminder: ScheduledReminder, at date: Date) -> String {
        let remainingSeconds = max(
            0,
            TimeInterval(reminder.trigger.minutes * 60) - session.elapsedSeconds(at: date)
        )
        return formattedTime(remainingSeconds)
    }

    private func formattedTime(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

struct SessionSummaryView: View {
    let summary: SessionSummary
    let session: Session
    let historySaveFailed: Bool
    let onRetry: () -> Void
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("今回のラン").font(.title.bold())
                LabeledContent("経過時間", value: Duration.seconds(summary.elapsedSeconds).formatted(.time(pattern: .hourMinuteSecond)))
                ForEach(ReminderKind.allCases, id: \.self) { kind in
                    let reminders = session.schedule.filter { $0.kinds.contains(kind) }
                    if !reminders.isEmpty {
                        let due = reminders.filter { $0.trigger.minutes <= session.elapsedMinutes(at: session.endedAt ?? .now) }
                        let taken = reminders.filter { session.records[$0.identifier]?.result == .taken }.count
                        let skipped = reminders.filter { session.records[$0.identifier]?.result == .skipped }.count
                        GroupBox(kind.defaultDisplayName) {
                            VStack(alignment: .leading) {
                                LabeledContent("到来した予定", value: "\(due.count)回")
                                LabeledContent("摂った", value: "\(taken)回")
                                LabeledContent("スキップ", value: "\(skipped)回")
                                LabeledContent("到来済み・未記録", value: "\(due.filter { session.records[$0.identifier] == nil }.count)回")
                            }
                        }
                    }
                }
                LabeledContent("終了までに到来した予定", value: "\(summary.dueCount)回")
                LabeledContent("摂った", value: "\(summary.takenCount)回")
                LabeledContent("スキップ", value: "\(summary.skippedCount)回")
                LabeledContent("到来済み・未記録", value: "\(summary.unrecordedCount)回")
                if summary.earlyRecordCount > 0 {
                    Text("摂った・スキップには、終了時点で未到来の予定への先行記録\(summary.earlyRecordCount)回を含みます。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text("未到来の予定は未記録に含めません。")
                    .font(.footnote).foregroundStyle(.secondary)
                if historySaveFailed {
                    Text("履歴を保存できませんでした。再試行するか、この記録を保存せずに戻れます。")
                        .foregroundStyle(.red)
                    Button("保存を再試行", action: onRetry)
                } else {
                    Text("このランを端末内の履歴に保存しました。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                GroupBox("補給計画をもっと詳しく") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("このアプリだけで補給のタイミングを確認・記録できます。詳しい補給計画はRunning Race Mate、走行中の確認・記録はランの足あとで。")
                        Link("Running Race MateをApp Storeで見る", destination: URL(string: "https://apps.apple.com/jp/app/running-race-mate/id6790132508")!)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(historySaveFailed ? "保存せずホームへ戻る" : "ホームへ戻る", action: onDone)
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .padding()
        }
        .modifier(AdaptiveLabeledContent())
        .navigationTitle("終了サマリ")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AdaptiveLabeledContent: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ViewBuilder
    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            content.labeledContentStyle(StackedLabeledContentStyle())
        } else {
            content
        }
    }
}

private struct StackedLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            configuration.label
            configuration.content.foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
