import SwiftUI

@main
struct RaceFuelTimerApp: App {
    @UIApplicationDelegateAdaptor(NotificationApplicationDelegate.self) private var applicationDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: Session?
    @State private var historySaveFailed = false
    private let historyStore = SessionHistoryStore()
    @State private var notificationsAreEnabledForCurrentSession = false
    @AppStorage("showsEarlyFuelingNote") private var showsEarlyFuelingNote = false
    @StateObject private var liveActivity = SessionLiveActivityController()
    @StateObject private var notificationScheduler = LocalNotificationScheduler()

    private func saveHistory() {
        guard let session, let entry = SessionHistoryEntry(session: session) else { return }
        do {
            try historyStore.save(entry)
            historySaveFailed = false
        } catch {
            historySaveFailed = true
        }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if let session, let summary = session.summary {
                    SessionSummaryView(summary: summary, session: session, historySaveFailed: historySaveFailed, onRetry: saveHistory) { self.session = nil }
                } else if let currentSession = session {
                    SessionTimerView(
                        session: currentSession,
                        notificationAuthorization: notificationScheduler.authorization,
                        liveActivityUnavailable: liveActivity.status == .unavailable,
                        showsEarlyFuelingNote: showsEarlyFuelingNote,
                        onSessionChange: { session = $0 },
                        onRecord: { reminderID, result in
                            guard var updatedSession = session,
                                  updatedSession.record(result, reminderID: reminderID, at: .now) else { return }
                            session = updatedSession
                            notificationScheduler.cancelReminder(reminderID)
                        },
                        onPause: {
                            notificationScheduler.cancelScheduledReminders()
                        },
                        onResume: { session in
                            guard notificationsAreEnabledForCurrentSession else { return }
                            let operationID = notificationScheduler.beginNotificationOperation()
                            Task {
                                await notificationScheduler.requestAuthorizationAndSchedule(
                                    for: session,
                                    operationID: operationID
                                )
                            }
                        }
                    ) { endedSession in
                        notificationScheduler.cancelScheduledReminders()
                        notificationsAreEnabledForCurrentSession = false
                        session = endedSession
                        saveHistory()
                    }
                } else {
                    HomeView {
                        ContentView(showsEarlyFuelingNote: $showsEarlyFuelingNote) { plan, shouldRequestNotificationPermission in
                            guard let newSession = try? Session(plan: plan) else { return }
                            session = newSession
                            notificationsAreEnabledForCurrentSession = shouldRequestNotificationPermission

                            let operationID = notificationScheduler.beginNotificationOperation()
                            guard shouldRequestNotificationPermission else { return }
                            Task {
                                await notificationScheduler.requestAuthorizationAndSchedule(
                                    for: newSession,
                                    operationID: operationID
                                )
                            }
                        }
                    }
                }
            }
            .id(session != nil)
            .onChange(of: session) { _, updated in
                liveActivity.synchronize(session: updated)
            }
            .task(id: scenePhase) {
                liveActivity.synchronize(session: session)
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    liveActivity.synchronize(session: session)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { session?.synchronizeAfterInterruption(at: .now) }
                liveActivity.synchronize(session: session, force: phase == .active)
            }
        }
    }
}

private struct HomeView<TimerContent: View>: View {
    @ViewBuilder let timerContent: () -> TimerContent
    @State private var showingSafety = false
    @State private var showingPrivacy = false
    @State private var latestArtwork: CGImage?
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    private var japanese: Bool { locale.language.languageCode?.identifier == "ja" }
    private func tr(_ ja: String, _ en: String) -> String { japanese ? ja : en }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("ランの足あと", "Running Footprints")).font(.largeTitle.bold())
                    Text(tr("走った日を、あなただけの作品に。", "Turn your run into a memory."))
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(latestArtwork == nil ? tr("作例（架空の記録）", "Sample (fictional run)") : tr("最近保存した作品", "Recently saved artwork"))
                        .font(.headline)
                    Group {
                        if let latestArtwork {
                            Image(decorative: latestArtwork, scale: 1).resizable().scaledToFit()
                        } else {
                            RunPostcardCard(background: RunPostcardBackground(), date: Date(timeIntervalSince1970: 1767225600),
                                           distance: "5 km", duration: tr("28分", "28 min"),
                                           note: tr("朝の空気が気持ちよかった", "Fresh morning air"), isDemo: true, japanese: japanese)
                                .environment(\.dynamicTypeSize, .medium)
                                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                        }
                    }.frame(maxWidth: 230, maxHeight: 260)
                     .frame(maxWidth: .infinity)
                     .clipShape(RoundedRectangle(cornerRadius: 14))
                     .accessibilityHidden(true)
                    NavigationLink {
                        RunPostcardView()
                    } label: {
                        Label(tr("絵はがきを作る", "Create a postcard"), systemImage: "photo.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }.buttonStyle(.borderedProminent)
                    Text(tr("GPSなし・写真でも作れます", "No GPS needed — use a photo too"))
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(16)
                 .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                VStack(spacing: 8) {
                    NavigationLink { RouteArtView() } label: {
                        homeRow(tr("ルートアートを作る", "Create route art"), icon: "map")
                    }
                    NavigationLink { ProbeSavedArtworks() } label: {
                        homeRow(tr("保存した作品を見る", "Saved artwork"), icon: "photo.on.rectangle")
                    }
                    NavigationLink(destination: timerContent) {
                        homeRow(tr("補給タイマーを使う", "Fueling timer"), icon: "timer")
                    }
                    NavigationLink { SessionHistoryView() } label: {
                        homeRow(tr("ランの履歴", "Run history"), icon: "clock.arrow.circlepath")
                    }
                }.buttonStyle(.plain)
            }.frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .onAppear { refreshLatestArtwork() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshLatestArtwork() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("情報", systemImage: "info.circle") {
                    Button("安全上の注意") { showingSafety = true }
                    Button("プライバシーとサポート") { showingPrivacy = true }
                }
            }
        }
        .sheet(isPresented: $showingSafety) {
            SafetyInformationView(isOnboarding: false, onCompleteOnboarding: {})
        }
        .sheet(isPresented: $showingPrivacy) { PrivacyInformationView() }
    }

    private func homeRow(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 28)
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(14)
         .frame(maxWidth: .infinity, alignment: .leading)
         .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
         .contentShape(Rectangle())
    }

    private func refreshLatestArtwork() {
        latestArtwork = (try? ProbeSavedArtworks.directory()).flatMap { ProbeArtworkLibrary.latestThumbnail(in: $0) }
    }
}
