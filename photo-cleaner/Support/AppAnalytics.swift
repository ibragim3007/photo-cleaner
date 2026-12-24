import FirebaseAnalytics
import FirebaseCore
import Foundation
import UIKit

/// Where the events go, besides Firebase.
enum AnalyticsConfig {
    /// The dashboard's server (`analytics/` in this repository). Without an address nothing is
    /// collected for it. In Debug it's the one on this Mac, reached from the Simulator; TestFlight
    /// and the App Store send to the deployed one, which tells them apart by `environment`.
    static let endpoint: URL? = {
        #if DEBUG
        URL(string: "http://localhost:4000/api/events")
        #else
        URL(string: "https://clean-me.up.railway.app/api/events")
        #endif
    }()
}

/// What an event's parameter can be.
protocol AnalyticsValue {
    var stored: AppAnalytics.Value { get }
}

extension String: AnalyticsValue {
    var stored: AppAnalytics.Value { .text(self) }
}

extension Int: AnalyticsValue {
    var stored: AppAnalytics.Value { .number(self) }
}

/// What people do in the app, for the dashboard in `analytics/` (events are listed in its
/// `EVENTS.md`) and for Firebase.
///
/// Anonymous: an install is a random ID, replaced by a new one after «Удалить аккаунт». It's
/// tied to RevenueCat's own anonymous ID, so that renewals and refunds find their way to it
/// (`PremiumAccess.linkAnalytics()`). Nothing about the library is ever sent — no photos, names, counts or sizes of it:
/// the app promises that the analysis stays on the iPhone.
///
/// Events wait in a file until the server takes them, so being offline loses nothing.
@MainActor
final class AppAnalytics {
    static let shared = AppAnalytics()

    enum Value: Codable, Equatable {
        case text(String)
        case number(Int)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                self = .number(number)
            } else {
                self = .text(try container.decode(String.self))
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let text): try container.encode(text)
            case .number(let number): try container.encode(number)
            }
        }
    }

    struct Event: Codable, Equatable {
        let id: UUID
        let sessionId: UUID
        /// Number within the install: the order that doesn't depend on the clock.
        let seq: Int
        let name: String
        let params: [String: Value]
        /// Seconds the app has been on screen since it was installed.
        let activeSeconds: Double
        let appVersion: String
        let occurredAt: Date
    }

    struct Batch: Codable {
        struct Install: Codable {
            let id: UUID
            let environment: String
            let osVersion: String
            let locale: String
            /// Of the iPhone, not of the app: which translations are worth making.
            let language: String?
            /// The region set on the iPhone. Not a location: nothing asks where the person is.
            let country: String?
            /// Apple's identifier, like `iPhone18,1`.
            let deviceModel: String
            let isPremium: Bool
            /// `nil` until RevenueCat is running.
            let revenueCatId: String?
        }

        let sentAt: Date
        let install: Install
        let events: [Event]
    }

    enum Delivery {
        case accepted
        /// The server will never take this batch: there's no use keeping it.
        case rejected
        /// No connection, or the server is down: try again later.
        case failed
    }

    /// Away for longer than this, coming back is a new visit.
    static let sessionBreak: TimeInterval = 30 * 60
    static let batchSize = 100
    /// Swipes leave as one event per this many at most: a crash loses no more.
    static let swipeTallyLimit = 25
    /// Past this the oldest events give way.
    static let queueLimit = 2000

    private(set) var queue: [Event] = []

    private let defaults: UserDefaults
    private let file: URL
    private let isEnabled: Bool
    private let revenueCatID: @MainActor () -> String?
    private let isPremium: @MainActor () -> Bool
    private let deliver: (Batch) async -> Delivery

    /// This install in the dashboard; `nil` while nothing is collected for it.
    var linkID: String? { isEnabled ? installID.uuidString.lowercased() : nil }

    private var installID: UUID
    private var sessionID = UUID()
    /// On screen since this moment of `ProcessInfo.systemUptime`; `nil` in the background.
    private var activeSince: TimeInterval?
    private var leftAt: Date?
    /// Swipes made since the last event.
    private var swipeTally: (media: String, count: Int, toDelete: Int)?
    private var isSending = false
    private var pendingFlush: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private static let installKey = "analytics.install"
    private static let seqKey = "analytics.seq"
    private static let activeKey = "analytics.activeSeconds"

    init(
        defaults: UserDefaults = .standard,
        file: URL = .applicationSupportDirectory.appending(path: "analytics-queue.json"),
        isEnabled: Bool = AnalyticsConfig.endpoint != nil && !ProcessInfo.isPreviewOrTest,
        revenueCatID: @escaping @MainActor () -> String? = { PremiumAccess.shared.revenueCatID },
        isPremium: @escaping @MainActor () -> Bool = { PremiumAccess.shared.isPremium },
        deliver: @escaping (Batch) async -> Delivery = AppAnalytics.post
    ) {
        self.defaults = defaults
        self.file = file
        self.isEnabled = isEnabled
        self.revenueCatID = revenueCatID
        self.isPremium = isPremium
        self.deliver = deliver
        installID = Self.installID(in: defaults)
        guard isEnabled else { return }
        if let data = try? Data(contentsOf: file) {
            queue = (try? Self.decoder.decode([Event].self, from: data)) ?? []
        }
    }

    // MARK: - Tracking

    func track(_ name: String, _ params: [String: any AnalyticsValue] = [:], notForFirebase: Set<String> = []) {
        // First what came before it.
        sendSwipes()
        let values = params.mapValues(\.stored)
        sendToFirebase(name, values.filter { !notForFirebase.contains($0.key) })
        guard isEnabled else { return }

        let seq = defaults.integer(forKey: Self.seqKey) + 1
        defaults.set(seq, forKey: Self.seqKey)
        saveActiveTime()
        queue.append(Event(
            id: UUID(), sessionId: sessionID, seq: seq, name: name, params: values,
            activeSeconds: activeSeconds, appVersion: Self.appVersion, occurredAt: .now
        ))
        if queue.count > Self.queueLimit { queue.removeFirst(queue.count - Self.queueLimit) }
        flushSoon()
    }

    /// Counts a swipe. They're many, so they go together: with the next event, on leaving the app,
    /// or once there are `swipeTallyLimit` of them.
    func countSwipe(of media: String, toDelete: Bool) {
        if swipeTally?.media != media { sendSwipes() }
        var tally = swipeTally ?? (media, 0, 0)
        tally.count += 1
        if toDelete { tally.toDelete += 1 }
        swipeTally = tally
        if tally.count >= Self.swipeTallyLimit { sendSwipes() }
    }

    private func sendSwipes() {
        guard let tally = swipeTally else { return }
        swipeTally = nil
        track("swipes_done", ["mode": tally.media, "count": tally.count, "to_delete": tally.toDelete])
    }

    private func sendToFirebase(_ name: String, _ params: [String: Value]) {
        guard !ProcessInfo.isPreviewOrTest, FirebaseApp.app() != nil,
              // Firebase counts sessions itself, and keeps this name for its own.
              !["session_start", "app_background"].contains(name) else { return }
        Analytics.logEvent(name, parameters: params.mapValues { value -> Any in
            switch value {
            case .text(let text): text
            case .number(let number): number
            }
        })
    }

    // MARK: - Visits

    /// Call once, at launch.
    func start() {
        guard isEnabled, observers.isEmpty else { return }
        appDidOpen()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AppAnalytics.shared.appDidLeave() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AppAnalytics.shared.appDidOpen() }
            },
        ]
    }

    func appDidOpen(at date: Date = .now) {
        guard activeSince == nil else { return }
        activeSince = ProcessInfo.processInfo.systemUptime
        if let leftAt, date.timeIntervalSince(leftAt) < Self.sessionBreak { return }
        if leftAt != nil { sessionID = UUID() }
        track("session_start")
    }

    func appDidLeave(at date: Date = .now) {
        track("app_background")
        saveActiveTime()
        activeSince = nil
        leftAt = date
        // iOS may close the app from here on.
        save()
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await flush()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private var activeSeconds: Double {
        let current = activeSince.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0
        return defaults.double(forKey: Self.activeKey) + max(0, current)
    }

    /// With every event, not only on leaving: a crash must not turn the time back.
    private func saveActiveTime() {
        defaults.set(activeSeconds, forKey: Self.activeKey)
        if activeSince != nil { activeSince = ProcessInfo.processInfo.systemUptime }
    }

    // MARK: - Starting over

    /// Forgets this install: whatever comes next belongs to a new one.
    /// Call after the app's `UserDefaults` are erased.
    func reset() {
        pendingFlush?.cancel()
        pendingFlush = nil
        queue = []
        swipeTally = nil
        try? FileManager.default.removeItem(at: file)
        for key in [Self.installKey, Self.seqKey, Self.activeKey] { defaults.removeObject(forKey: key) }
        installID = Self.installID(in: defaults)
        sessionID = UUID()
        if activeSince != nil { activeSince = ProcessInfo.processInfo.systemUptime }
        if isEnabled { track("session_start") }
    }

    private static func installID(in defaults: UserDefaults) -> UUID {
        if let id = defaults.string(forKey: installKey).flatMap(UUID.init) { return id }
        let id = UUID()
        defaults.set(id.uuidString, forKey: installKey)
        return id
    }

    // MARK: - Sending

    /// A few seconds later, so that events leave together.
    private func flushSoon() {
        guard pendingFlush == nil, activeSince != nil else { return }
        pendingFlush = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            pendingFlush = nil
            save()
            await flush()
        }
    }

    /// Sends what's waiting, batch by batch, until it's all gone or the server stops taking it.
    func flush() async {
        guard isEnabled, !isSending else { return }
        isSending = true
        defer { isSending = false }
        while !queue.isEmpty {
            let events = Array(queue.prefix(Self.batchSize))
            let install = Batch.Install(
                id: installID, environment: Self.environment,
                osVersion: UIDevice.current.systemVersion, locale: Locale.current.identifier,
                language: Locale.preferredLanguages.first.flatMap { Locale.Language(identifier: $0).languageCode?.identifier },
                country: Locale.current.region?.identifier, deviceModel: Self.deviceModel, isPremium: isPremium(),
                revenueCatId: revenueCatID()
            )
            let result = await deliver(Batch(sentAt: .now, install: install, events: events))
            guard result != .failed else { return }
            // By ID: the queue may have moved on meanwhile.
            let sent = Set(events.map(\.id))
            queue.removeAll { sent.contains($0.id) }
            save()
        }
    }

    private func save() {
        guard isEnabled else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Self.encoder.encode(queue).write(to: file, options: .atomic)
    }

    private static func post(_ batch: Batch) async -> Delivery {
        guard let endpoint = AnalyticsConfig.endpoint, let body = try? encoder.encode(batch) else { return .rejected }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .failed }
        switch status {
        case 200..<300: return .accepted
        case 400, 413, 422: return .rejected
        default: return .failed
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }()

    private static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"

    private static let deviceModel: String = {
        // In the Simulator `uname` names the Mac's processor.
        if let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return model }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    private static let environment: String = {
        #if DEBUG
        "debug"
        #else
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "appstore"
        #endif
    }()
}
