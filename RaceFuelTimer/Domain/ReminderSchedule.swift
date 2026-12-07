import Foundation

enum ReminderKind: String, CaseIterable, Hashable {
    case hydration
    case fuel
    case gel
    case minerals
    case caffeine

    var defaultDisplayName: String {
        switch self {
        case .hydration:
            "補給"
        case .fuel:
            "補給"
        case .gel:
            "ジェル"
        case .minerals:
            "塩分・ミネラル"
        case .caffeine:
            "カフェイン"
        }
    }
}

enum ReminderTrigger: Hashable {
    case elapsedMinutes(Int)

    var minutes: Int {
        switch self {
        case let .elapsedMinutes(minutes):
            minutes
        }
    }
}

struct ReminderSetting: Equatable {
    let isEnabled: Bool
    let firstReminderMinutes: Int?
    let repeatIntervalMinutes: Int?
    let displayName: String

    init(
        isEnabled: Bool,
        firstReminderMinutes: Int? = nil,
        repeatIntervalMinutes: Int? = nil,
        displayName: String = ""
    ) {
        self.isEnabled = isEnabled
        self.firstReminderMinutes = firstReminderMinutes
        self.repeatIntervalMinutes = repeatIntervalMinutes
        self.displayName = displayName
    }
}

struct ReminderPlan: Equatable {
    static let maximumScheduledReminders = 60
    static let allowedReminderMinutes = 10...240
    static let allowedNotificationEndMinutes = 30...1440

    let hydration: ReminderSetting
    let fuel: ReminderSetting
    let notificationEndMinutes: Int
    let additionalSettings: [ReminderKind: ReminderSetting]

    init(
        hydration: ReminderSetting,
        fuel: ReminderSetting,
        notificationEndMinutes: Int = 240,
        additionalSettings: [ReminderKind: ReminderSetting] = [:]
    ) {
        self.hydration = hydration
        self.fuel = fuel
        self.notificationEndMinutes = notificationEndMinutes
        self.additionalSettings = additionalSettings
    }

    func setting(for kind: ReminderKind) -> ReminderSetting {
        switch kind {
        case .hydration:
            hydration
        case .fuel:
            fuel
        case .gel, .minerals, .caffeine:
            additionalSettings[kind] ?? .init(isEnabled: false)
        }
    }

    func validationErrors() -> [ReminderPlanValidationError] {
        var errors: [ReminderPlanValidationError] = []
        for kind in [ReminderKind.hydration, .gel, .minerals, .caffeine] {
            let setting = setting(for: kind)
            guard setting.isEnabled else { continue }

            if let firstReminderMinutes = setting.firstReminderMinutes {
                if !Self.allowedReminderMinutes.contains(firstReminderMinutes) {
                    errors.append(.firstReminderOutOfRange(kind))
                } else if kind != .hydration && firstReminderMinutes > notificationEndMinutes {
                    errors.append(.firstReminderAfterEnd(kind))
                }
            } else {
                errors.append(.missingFirstReminder(kind))
            }

            if let repeatIntervalMinutes = setting.repeatIntervalMinutes {
                if !Self.allowedReminderMinutes.contains(repeatIntervalMinutes) {
                    errors.append(.repeatIntervalOutOfRange(kind))
                }
            } else {
                errors.append(.missingRepeatInterval(kind))
            }

            if setting.displayName.trimmingCharacters(in: .whitespacesAndNewlines).count > 30 {
                errors.append(.displayNameTooLong(kind))
            }
            if !Self.allowedNotificationEndMinutes.contains(notificationEndMinutes) {
                errors.append(.notificationEndOutOfRange)
            }
        }

        guard errors.isEmpty else { return errors }

        if scheduledRemindersUnchecked().count > Self.maximumScheduledReminders {
            errors.append(.tooManyScheduledReminders)
        }

        return errors
    }

    func schedule() -> Result<[ScheduledReminder], ReminderPlanValidationError> {
        if let error = validationErrors().first {
            return .failure(error)
        }

        return .success(scheduledRemindersUnchecked())
    }

    private func scheduledRemindersUnchecked() -> [ScheduledReminder] {
        let kinds: [ReminderKind] = [.hydration, .gel, .minerals, .caffeine]
        return kinds.flatMap { kind -> [ScheduledReminder] in
            let setting = setting(for: kind)
            guard setting.isEnabled, let first = setting.firstReminderMinutes,
                  let interval = setting.repeatIntervalMinutes, interval > 0 else { return [] }
            let message = setting.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            return stride(from: first, through: notificationEndMinutes, by: interval).map { minute in
                ScheduledReminder(
                    trigger: .elapsedMinutes(minute),
                    kinds: [kind],
                    displayNames: [kind: message.isEmpty ? (kind == .hydration ? "補給の時間です" : "\(kind.defaultDisplayName)の時間です") : message]
                )
            }
        }.sorted { lhs, rhs in
            lhs.trigger.minutes == rhs.trigger.minutes
                ? lhs.identifier < rhs.identifier
                : lhs.trigger.minutes < rhs.trigger.minutes
        }
    }
}

enum ReminderPlanValidationError: Error, Equatable {
    case noReminderEnabled
    case missingFirstReminder(ReminderKind)
    case firstReminderOutOfRange(ReminderKind)
    case firstReminderAfterEnd(ReminderKind)
    case missingRepeatInterval(ReminderKind)
    case repeatIntervalOutOfRange(ReminderKind)
    case displayNameTooLong(ReminderKind)
    case notificationEndOutOfRange
    case tooManyScheduledReminders
}

struct ScheduledReminder: Equatable, Hashable {
    let trigger: ReminderTrigger
    let kinds: Set<ReminderKind>
    let displayNames: [ReminderKind: String]

    var identifier: String {
        let kindsComponent = kinds.map(\.rawValue).sorted().joined(separator: "-")
        return "reminder-\(trigger.minutes)-\(kindsComponent)"
    }
}

struct ReminderExecutionState: Equatable {
    private(set) var deliveredReminderIDs: Set<String> = []

    mutating func markDelivered(_ reminder: ScheduledReminder) {
        deliveredReminderIDs.insert(reminder.identifier)
    }

    mutating func markDelivered(remindersUpTo elapsedMinutes: Int, in schedule: [ScheduledReminder]) {
        for reminder in schedule where reminder.trigger.minutes <= elapsedMinutes {
            markDelivered(reminder)
        }
    }

    func nextReminder(
        in schedule: [ScheduledReminder],
        afterElapsedMinutes elapsedMinutes: Int
    ) -> ScheduledReminder? {
        schedule.first {
            $0.trigger.minutes > elapsedMinutes && !deliveredReminderIDs.contains($0.identifier)
        }
    }
}

enum SessionState: Equatable {
    case running
    case paused
    case ended
}

struct Session: Equatable {
    let id = UUID()
    private(set) var state: SessionState
    let startedAt: Date
    private(set) var pausedAt: Date?
    private(set) var endedAt: Date?
    private(set) var totalPausedSeconds: TimeInterval
    let schedule: [ScheduledReminder]
    private(set) var records: [String: IntakeRecord] = [:]
    private(set) var reminderExecutionState: ReminderExecutionState

    init(plan: ReminderPlan, startedAt: Date = .now) throws {
        state = .running
        self.startedAt = startedAt
        pausedAt = nil
        endedAt = nil
        totalPausedSeconds = 0
        schedule = try plan.schedule().get()
        reminderExecutionState = ReminderExecutionState()
    }

    mutating func pause(at date: Date) {
        guard state == .running else { return }

        state = .paused
        pausedAt = date
    }

    @discardableResult
    mutating func resume(at date: Date) -> Bool {
        guard state == .paused, let pausedAt, date >= pausedAt else { return false }

        totalPausedSeconds += date.timeIntervalSince(pausedAt)
        self.pausedAt = nil
        state = .running
        return true
    }

    mutating func end(at date: Date) {
        guard state != .ended else { return }

        if state == .paused, let pausedAt {
            totalPausedSeconds += max(0, date.timeIntervalSince(pausedAt))
            self.pausedAt = nil
        }
        endedAt = date
        state = .ended
    }

    mutating func markDelivered(_ reminder: ScheduledReminder) {
        reminderExecutionState.markDelivered(reminder)
    }

    mutating func synchronizeAfterInterruption(at date: Date) {
        guard state == .running else { return }

        reminderExecutionState.markDelivered(
            remindersUpTo: elapsedMinutes(at: date),
            in: schedule
        )
    }

    func elapsedSeconds(at date: Date) -> TimeInterval {
        let endDate = endedAt ?? pausedAt ?? date
        return max(0, endDate.timeIntervalSince(startedAt) - totalPausedSeconds)
    }

    func elapsedMinutes(at date: Date) -> Int {
        Int(elapsedSeconds(at: date) / 60)
    }

    func nextReminder(at date: Date) -> ScheduledReminder? {
        reminderExecutionState.nextReminder(
            in: schedule.filter { records[$0.identifier] == nil },
            afterElapsedMinutes: elapsedMinutes(at: date)
        )
    }

    func nextReminder(for kind: ReminderKind, at date: Date) -> ScheduledReminder? {
        reminderExecutionState.nextReminder(
            in: schedule.filter { $0.kinds.contains(kind) && records[$0.identifier] == nil },
            afterElapsedMinutes: elapsedMinutes(at: date)
        )
    }
}

enum IntakeResult: String, Codable {
    case taken
    case skipped
}

struct IntakeRecord: Codable, Equatable {
    let reminderID: String
    let recordedAt: Date
    let result: IntakeResult
}

struct SessionSummary: Codable, Equatable {
    let elapsedSeconds: TimeInterval
    let dueCount: Int
    let takenCount: Int
    let skippedCount: Int
    let unrecordedCount: Int
    let earlyRecordCount: Int
}

extension Session {
    // 到来済みの未記録を優先し、なければ次回予定を先行記録できる。
    func recordingTarget(at date: Date, kind: ReminderKind? = nil) -> ScheduledReminder? {
        let unrecorded = schedule.filter { reminder in
            records[reminder.identifier] == nil && (kind.map { reminder.kinds.contains($0) } ?? true)
        }
        return unrecorded.first { $0.trigger.minutes <= elapsedMinutes(at: date) }
            ?? unrecorded.first
    }

    @discardableResult
    mutating func record(_ result: IntakeResult, reminderID: String, at date: Date) -> Bool {
        guard state == .running,
              let reminder = schedule.first(where: { $0.identifier == reminderID }),
              let kind = reminder.kinds.first,
              recordingTarget(at: date, kind: kind)?.identifier == reminderID,
              records[reminderID] == nil else { return false }
        records[reminderID] = IntakeRecord(reminderID: reminderID, recordedAt: date, result: result)
        return true
    }

    func pendingReminders(at date: Date) -> [ScheduledReminder] {
        guard state == .running else { return [] }
        return schedule.filter {
            records[$0.identifier] == nil && TimeInterval($0.trigger.minutes * 60) > elapsedSeconds(at: date)
        }
    }

    var summary: SessionSummary? {
        guard state == .ended, let endedAt else { return nil }
        let due = schedule.filter { $0.trigger.minutes <= elapsedMinutes(at: endedAt) }
        return SessionSummary(
            elapsedSeconds: elapsedSeconds(at: endedAt),
            dueCount: due.count,
            takenCount: records.values.filter { $0.result == .taken }.count,
            skippedCount: records.values.filter { $0.result == .skipped }.count,
            unrecordedCount: due.filter { records[$0.identifier] == nil }.count,
            earlyRecordCount: schedule.filter {
                $0.trigger.minutes > elapsedMinutes(at: endedAt) && records[$0.identifier] != nil
            }.count
        )
    }
}

struct SessionHistoryEntry: Codable, Equatable, Identifiable {
    let id: UUID
    let startedAt: Date
    let endedAt: Date
    let summary: SessionSummary
    let records: [IntakeRecord]

    init?(session: Session) {
        guard let endedAt = session.endedAt, let summary = session.summary else { return nil }
        id = session.id
        startedAt = session.startedAt
        self.endedAt = endedAt
        self.summary = summary
        records = session.records.values.sorted { $0.recordedAt < $1.recordedAt }
    }
}

struct WeeklyHistorySummary {
    let runCount: Int
    let elapsedSeconds: TimeInterval
    let dueCount: Int
    let takenCount: Int
    let skippedCount: Int
    let unrecordedCount: Int
    let earlyRecordCount: Int

    init?(entries: [SessionHistoryEntry], now: Date, calendar: Calendar) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return nil }
        let runs = entries.filter { $0.startedAt >= week.start && $0.startedAt < week.end }
        runCount = runs.count
        elapsedSeconds = runs.reduce(0) { $0 + $1.summary.elapsedSeconds }
        dueCount = runs.reduce(0) { $0 + $1.summary.dueCount }
        takenCount = runs.reduce(0) { $0 + $1.summary.takenCount }
        skippedCount = runs.reduce(0) { $0 + $1.summary.skippedCount }
        unrecordedCount = runs.reduce(0) { $0 + $1.summary.unrecordedCount }
        earlyRecordCount = runs.reduce(0) { $0 + $1.summary.earlyRecordCount }
    }
}
