import Foundation
import Observation
import TimetrackCore

/// State of the "Heute" screen: running timer, today's evaluated day and the time account balance.
/// All numbers come from the backend; this store only starts/stops the timer and displays results.
@MainActor
@Observable
public final class TodayStore {
    public private(set) var running: Segment?
    public private(set) var day: DayEvaluation?
    public private(set) var account: TimeAccount?
    public private(set) var segments: [Segment] = []
    /// H3: context for the "Jetzt" sheet and the top of "Heute". Both are optional extras: a failed read leaves them as they were.
    /// Planned end of today (plan day), and the account's places by id (names for the running entry).
    public private(set) var plannedEnd: Date?
    /// P13: today's plan blocks (empty without blocks, on a day off or for an old server).
    public private(set) var plannedBlocks: [PlanTimeBlock] = []
    /// N4: today's holiday or company day (e.g. "Heiligabend (halber Tag)"), nil on an ordinary day.
    public private(set) var todayHoliday: CalendarDay?
    public private(set) var places: [UUID: Place] = [:]
    private var contextDay: LocalDay?
    public private(set) var isLoading = false
    /// When the last successful load finished (widgets publish a fresh "updated" time from it).
    public private(set) var lastLoaded: Date?
    public var error: TimetrackError?
    /// Reports user-initiated start/stop results (never loads); the app maps them to feedback.
    public var onOutcome: StoreOutcomeHandler?
    /// Called after the displayed state changed (load finished, action queued or delivered); the watch app publishes its snapshot from it.
    public var onChange: (@MainActor () -> Void)?

    /// Timer actions that could not be delivered yet (offline queue, watch). Shown optimistically and sent when the server answers.
    public private(set) var pending: [QueuedTimerAction] = []
    /// X2: delayed "Fortführen" actions that were refused on delivery because the entries changed meanwhile; the user decides.
    public private(set) var attention: [QueuedTimerAction] = []
    /// True after the first successful server load of this store.
    public private(set) var hasLoadedLive = false
    /// U3: a start was refused because a timer already runs (started elsewhere: location automation, link, watch, web). The running timer
    /// is on screen after the reload; this notice only exists when the user asked for a different kind and may want to switch ("Wechseln").
    public struct TimerConflict: Sendable, Equatable {
        public let running: Segment
        public let requested: SegmentKind
    }
    public private(set) var conflict: TimerConflict?
    public func clearConflict() { conflict = nil }

    /// Last cached display state (App Group snapshot), shown until live data arrives.
    private var cachedSnapshot: WidgetSnapshot?

    /// H4: counts own timer actions (begin and end of each). A load whose answer was read before the latest action reached the server
    /// would show the timer as it was before that action (a started timer "stops" when returning to Heute); such answers are discarded.
    private var actionEpoch = 0
    /// X4: counts `load()` calls. Two loads without an action in between share one `actionEpoch`; only the answer (or error) of
    /// the latest load may change the state, an older response never overwrites a newer one.
    private var loadGeneration = 0

    /// Internal (not private): AppModel replaces the store when the session moves to another client (review finding 4).
    let client: APIClient
    private let calendar: DayCalendar
    private let queue: TimerActionQueue?
    /// X4: the account this store belongs to; queued actions are only delivered for it. `nil` until known (watch fast launch).
    public var accountId: UUID?

    /// With a `queue`, start/stop that cannot reach the server are stored and delivered later instead of failing.
    public init(client: APIClient, calendar: DayCalendar, queue: TimerActionQueue? = nil, accountId: UUID? = nil) {
        self.accountId = accountId
        self.client = client
        self.calendar = calendar
        self.queue = queue
    }

    /// Gives the screen something to show before the first server answer (and while offline).
    private func changed() { onChange?() }

    public func seed(snapshot: WidgetSnapshot?) { cachedSnapshot = snapshot }

    /// Restores actions persisted by an earlier launch.
    public func restorePending() async {
        guard let queue else { return }
        await refreshPending(queue)
    }

    private func refreshPending(_ queue: TimerActionQueue) async {
        pending = await queue.pending
        attention = await queue.needsAttention
    }

    /// X2: the user dismissed a delayed continue that could not be delivered (or started a new entry instead).
    public func dismissAttention(_ id: UUID) async {
        guard let queue else { return }
        await queue.discard(id: id)
        await refreshPending(queue)
        changed()
    }

    /// Explicit retry keeps the original event id; another conflict returns the item to the attention list.
    public func retryAttention(_ id: UUID) async {
        guard let queue, await queue.retry(id: id) else { return }
        await refreshPending(queue)
        changed()
        await drainQueue()
    }

    /// What a compact screen shows right now: live data, else queued actions on top of the cache.
    public var display: TodayDisplay {
        let base = hasLoadedLive
            ? TodayDisplay.live(running: running, day: day, account: account, segments: segments, updatedAt: lastLoaded)
            : TodayDisplay.cached(cachedSnapshot)
        return base.applying(pending)
    }

    /// H3: live outlook of the day (worked incl. the running entry, remaining, expected end, break status) at `now`.
    public func outlook(now: Date = .now) -> DayOutlook {
        DayOutlook(now: now, running: running, segments: segments, doneAtLoad: (day?.evaluatedWorkSeconds ?? 0) + (day?.creditSeconds ?? 0),
                   loadedAt: lastLoaded, targetSeconds: day?.targetSeconds ?? 0, plannedEnd: plannedEnd)
    }

    /// H3: the place of the running entry by name, when the entry has one and the account's places are known.
    public var runningPlace: Place? { running?.placeId.flatMap { places[$0] } }

    /// UX3: delivery state for the status line (nothing when all is well).
    public var syncStatus: SyncStatus { SyncStatus(pending: pending.count, networkError: error?.isNetworkError == true) }

    public var isAwaitingDelivery: Bool { !pending.isEmpty }
    public var timeZone: TimeZone { calendar.timeZone }
    public var todayLabel: LocalDay { calendar.day(for: .now) }

    /// `deferAccount`: the balance is fetched after the timer and the day are shown (compact screens; one round trip less before content).
    public func load(deferAccount: Bool = false) async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        defer { if generation == loadGeneration { isLoading = false } }
        let today = calendar.day(for: .now)
        let epoch = actionEpoch
        do {
            if deferAccount {
                async let timer = client.currentTimer()
                async let evaluation = client.getDay(today)
                let (timerValue, dayValue) = try await (timer, evaluation)
                guard epoch == actionEpoch, generation == loadGeneration else { return }
                apply(running: timerValue, day: dayValue, account: account)
                // Timer and day are on screen now; the balance follows without delaying them.
                error = nil
                lastLoaded = .now
                hasLoadedLive = true
                changed()
                let balance = try? await client.getTimeAccount(asOf: today)
                // An action (or a newer load) may have started while the balance was in flight; its answer belongs to an older state.
                if epoch == actionEpoch, generation == loadGeneration, today == calendar.day(for: .now) { account = balance }
            } else {
                async let timer = client.currentTimer()
                async let evaluation = client.getDay(today)
                async let balance = client.getTimeAccount(asOf: today)
                let (timerValue, dayValue, accountValue) = try await (timer, evaluation, balance)
                guard epoch == actionEpoch, generation == loadGeneration else { return }
                apply(running: timerValue, day: dayValue, account: accountValue)
            }
            error = nil
            lastLoaded = .now
            hasLoadedLive = true
            changed()
        } catch let failure as TimetrackError {
            if failure != .cancelled, generation == loadGeneration { error = failure }
            return
        } catch {
            if generation == loadGeneration { self.error = .cancelled }
            return
        }
        await drainQueue(reload: deferAccount)
        await loadContext(day: today)
    }

    /// U3: cheap check for a timer started or stopped elsewhere (location automation on the server, link, watch, web): one request; only when
    /// the running entry differs from what is shown, the full `load` follows. Skips while a load or an own action is in flight.
    public func refreshRunning() async {
        guard !isLoading else { return }
        let epoch = actionEpoch
        let generation = loadGeneration
        let latest: Segment?
        do { latest = try await client.currentTimer() } catch { return } // an unreachable server changes nothing
        guard epoch == actionEpoch, generation == loadGeneration, !isLoading else { return }
        // A queued (not yet delivered) action is shown on top of the live state; it must not be wiped by a stale read.
        guard pending.isEmpty else { return }
        if !hasLoadedLive || latest?.id != running?.id || latest?.version != running?.version || latest?.endedAt != running?.endedAt {
            await load(deferAccount: true)
        }
    }

    /// U3: "Wechseln": ends the timer that runs and starts `kind` instead.
    public func switchRunning(to kind: SegmentKind) async {
        conflict = nil
        if running != nil { await stop() }
        guard running == nil, error == nil else { return }
        await start(kind: kind)
    }

    /// U3: after a 409 `timer_already_running` the server state is read; true when a timer really runs (no error is shown then).
    private func resolveAlreadyRunning(requested: SegmentKind?) async -> Bool {
        await load(deferAccount: true)
        guard let running else { return false }
        if let requested, requested != running.kind { conflict = TimerConflict(running: running, requested: requested) }
        return true
    }

    private static func requestedKind(of command: QueuedTimerAction.Command) -> SegmentKind? {
        switch command {
        case .start(let kind): kind
        case .resume(let target): target.kind
        default: nil
        }
    }

    /// H3: planned end of today and the place names; read once per day, silently (not part of the day's numbers).
    private func loadContext(day: LocalDay) async {
        // Holidays are read on every load (a changed company-day setting must show without waiting for tomorrow).
        if let holidayList = try? await client.listHolidays(year: LocalDays.parse(day)?.year ?? 0) {
            todayHoliday = holidayList.first { $0.kind == .holiday && $0.covers(day) }
            changed()
        }
        guard contextDay != day else { return }
        let planned = try? await client.listPlanDays(from: day, to: day)
        let placeList = try? await client.listPlaces()
        if let planned {
            let plan = planned.first { $0.date == day }
            plannedEnd = PlannedDay(plan: plan, zone: calendar.timeZone).end
            plannedBlocks = plan.flatMap { $0.mode == .off ? nil : $0.blocks } ?? []
        }
        if let placeList { places = Dictionary(placeList.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        if planned != nil, placeList != nil { contextDay = day }
        changed()
    }

    private func apply(running timerValue: Segment?, day dayValue: DayEvaluation, account accountValue: TimeAccount?) {
        running = timerValue
        day = dayValue
        account = accountValue
        segments = (dayValue.segments ?? []).filter { !$0.voided }.sorted { $0.startedAt < $1.startedAt }
    }

    /// Sends queued actions (after a successful load, i.e. the server is reachable). Reloads once when something was delivered.
    public func drainQueue(reload: Bool = true) async {
        guard let queue, await queue.count > 0 else { return }
        actionEpoch += 1
        let result = await queue.drain(client: client, accountId: accountId)
        actionEpoch += 1
        await refreshPending(queue)
        changed()
        if result.needsAttention > 0, let refused = attention.last?.attention {
            // Surface the conflict (409 segment_overlap / 412 stale_version) and show the real state instead of guessing.
            let isServerFailure = refused.status >= 500 || refused.status == 429
            error = .api(status: refused.status, code: refused.code ?? "conflict",
                         message: isServerFailure ? "Der Server hat die gespeicherte Aktion mehrfach nicht angenommen" : "Fortführen nicht mehr möglich")
        } else if result.correctionFailed > 0 {
            // AUD3: the entry is booked, but with the time of delivery; the user should know and can correct it.
            error = .api(status: 409, code: "backdate_refused", message: "Die Uhrzeit konnte nicht auf den Zeitpunkt des Tastendrucks zurückgesetzt werden")
        }
        if result.delivered > 0 || result.needsAttention > 0, reload {
            let surfaced = error
            await load(deferAccount: true)
            if result.needsAttention > 0 || result.correctionFailed > 0, error == nil { error = surfaced }
        } else if result.unauthorized {
            error = .api(status: 401, code: APIErrorCode.unauthorized.rawValue, message: "Unauthorized")
        }
    }

    public func start(kind: SegmentKind = .work) async {
        await startCreating(kind: kind)
    }

    /// Starts and returns the id of the segment THIS call created; nil when it was queued, refused, or another timer already ran.
    @discardableResult
    private func startCreating(kind: SegmentKind) async -> UUID? {
        var created: UUID?
        conflict = nil
        actionEpoch += 1
        defer { actionEpoch += 1 }
        let eventId = UUID()
        let client = client
        if let queue {
            await performQueued(.init(id: eventId, command: .start(kind), queuedAt: .now), queue: queue, success: .timerStarted) {
                let segment = try await client.startTimer(clientEventId: eventId, kind: kind)
                self.running = segment
                created = segment.id
            }
            return created
        }
        await perform(success: .timerStarted, requested: kind) {
            let segment = try await retryOnNetworkError { try await client.startTimer(clientEventId: eventId, kind: kind) }
            self.running = segment
            created = segment.id
        }
        return created
    }

    /// H4: what "Fortführen" did, for an honest message ("Eintrag wieder geöffnet" / "Neuer Eintrag ab jetzt, die Lücke bleibt Pause" / "wird gesendet").
    public enum ContinueNotice: Sendable, Equatable { case reopened, startedNew, queued }
    public private(set) var continueNotice: ContinueNotice?
    public func clearContinueNotice() { continueNotice = nil }

    /// H4: the most recent finished entry of today that can be continued (nothing runs, nothing waits in the queue, kind is startable).
    public var continuableSegment: Segment? {
        guard running == nil, !pending.contains(where: { if case .stop = $0.command { false } else { true } }) else { return nil }
        return TimerCommand.continuable(in: segments)
    }

    /// H5: what every platform shows for "Fortführen" (kind, end of the entry, gap). Nil when nothing can be continued.
    public var continueOffer: ContinueOffer? {
        continuableSegment.flatMap { ContinueOffer(segment: $0) }
    }

    /// H4: gaps longer than this get two explicit options in the UI ("Fortführen (Lücke zählt mit)" / "Neu starten (Lücke bleibt Pause)").
    public static let longContinueGap: TimeInterval = ContinueOffer.longGap

    /// H4: how long ago the continuable entry ended. Reopening counts this gap as time of the entry (server rule since contract 0.27.0).
    public func continueGap(now: Date = .now) -> TimeInterval? {
        continuableSegment?.endedAt.map { max(0, now.timeIntervalSince($0)) }
    }

    /// H4: continues `continuableSegment`: reopens it (`endedAt: null`); a server that cannot or will not reopen gets a new segment of the same
    /// kind/place/note from now instead (the gap stays a pause). Unreachable server: queued like start/stop.
    @discardableResult
    public func continueLast(startNew: Bool = false) async -> Bool {
        guard let segment = continuableSegment else { return false }
        actionEpoch += 1
        defer { actionEpoch += 1 }
        continueNotice = nil
        let target = QueuedTimerAction.ContinueTarget(segment)
        let eventId = UUID()
        let client = client
        let attempt: () async throws -> Void = {
            let result = try await TimerActionQueue.resume(target, client: client, clientEventId: eventId, startNewOnly: startNew)
            self.running = result.segment
            self.continueNotice = result.mode == .reopened ? .reopened : .startedNew
        }
        if let queue {
            await performQueued(.init(id: eventId, command: startNew ? .start(target.kind) : .resume(target), queuedAt: .now, placeId: startNew ? target.placeId : nil), queue: queue, success: .timerStarted, attempt)
            if pending.contains(where: { $0.id == eventId }) { continueNotice = .queued }
            return running != nil || continueNotice == .queued
        }
        await perform(success: .timerStarted, requested: target.kind) {
            let result = try await retryOnNetworkError { try await TimerActionQueue.resume(target, client: client, clientEventId: eventId, startNewOnly: startNew) }
            self.running = result.segment
            self.continueNotice = result.mode == .reopened ? .reopened : .startedNew
        }
        return running != nil
    }

    public func stop() async {
        actionEpoch += 1
        defer { actionEpoch += 1 }
        let eventId = UUID()
        let client = client
        if let queue {
            // Bind the stop to the running segment unless a start waits in the queue (its segment id is not known yet).
            let startQueued = pending.contains { if case .stop = $0.command { false } else { true } }
            let action = QueuedTimerAction(id: eventId, command: .stop, queuedAt: .now, expectedSegmentId: startQueued ? nil : running?.id)
            await performQueued(action, queue: queue, success: .timerStopped) {
                _ = try await client.stopTimer(clientEventId: eventId)
                self.running = nil
            }
            return
        }
        await perform(success: .timerStopped) {
            _ = try await retryOnNetworkError { try await client.stopTimer(clientEventId: eventId) }
            self.running = nil
        }
    }

    /// H2: corrects the running segment (start time, kind, note) from the "Jetzt" sheet. Needs the server; returns true on success.
    @discardableResult
    public func correctRunning(_ correction: SegmentCorrection) async -> Bool {
        guard let segment = running else { return false }
        actionEpoch += 1
        defer { actionEpoch += 1 }
        let client = client
        do {
            _ = try await client.correctSegment(id: segment.id, correction, ifMatchVersion: segment.version)
            onOutcome?(.saved)
            await load(deferAccount: true)
            return true
        } catch let thrown as TimetrackError {
            if thrown != .cancelled { onOutcome?(.failed); error = thrown }
        } catch {
            self.error = .cancelled
        }
        return false
    }

    /// H3: moves the start of the running entry by `minutes` earlier (negative: later), never into the future. Needs the server.
    @discardableResult
    public func shiftRunningStart(byMinutes minutes: Int, now: Date = .now) async -> Bool {
        guard let segment = running else { return false }
        let target = min(now, segment.startedAt.addingTimeInterval(TimeInterval(-minutes * 60)))
        return await correctRunning(SegmentCorrection(startedAt: target, reason: "Korrektur im laufenden Eintrag"))
    }

    /// H3: "start at a custom time" = start now, then move the beginning back (two honest steps with existing endpoints).
    /// If the correction is refused (e.g. an overlap) the timer keeps running from now and the error is shown.
    public func start(kind: SegmentKind, since: Date, now: Date = .now) async {
        // Review finding 7: only the segment this call created is moved, never a timer that was started elsewhere meanwhile.
        guard let created = await startCreating(kind: kind), running?.id == created, since < now.addingTimeInterval(-60) else { return }
        await correctRunning(SegmentCorrection(startedAt: since, reason: "Korrektur im laufenden Eintrag"))
    }

    /// One attempt; unreachable server (transport error, 5xx, 429) stores the action with the same event id instead of failing.
    private func performQueued(_ action: QueuedTimerAction, queue: TimerActionQueue, success: StoreOutcome, _ attempt: () async throws -> Void) async {
        // Earlier queued actions go first, otherwise the order of the user's presses would be lost.
        if await queue.count > 0 {
            await enqueue(action, queue: queue, success: success)
            await drainQueue()
            return
        }
        do {
            try await attempt()
            onOutcome?(success)
            await load(deferAccount: true)
        } catch let thrown as TimetrackError {
            if thrown.isNetworkError || (thrown.status ?? 0) >= 500 || thrown.status == 429 {
                await enqueue(action, queue: queue, success: success)
            } else if thrown.knownCode == .timerAlreadyRunning, await resolveAlreadyRunning(requested: Self.requestedKind(of: action.command)) {
                // U3: not a failure; the timer that runs is shown now.
            } else {
                if thrown != .cancelled { onOutcome?(.failed) }
                await load(deferAccount: true)
                if thrown != .cancelled { error = thrown }
            }
        } catch {
            self.error = .cancelled
        }
    }

    private func enqueue(_ action: QueuedTimerAction, queue: TimerActionQueue, success: StoreOutcome) async {
        var action = action
        if action.accountId == nil { action.accountId = accountId }
        await queue.enqueue(action)
        await refreshPending(queue)
        changed()
        onOutcome?(success)
    }

    private func perform(success: StoreOutcome, requested: SegmentKind? = nil, _ action: () async throws -> Void) async {
        var failure: TimetrackError?
        do {
            try await action()
            onOutcome?(success)
        } catch let thrown as TimetrackError {
            failure = thrown
        } catch {
            failure = .cancelled
        }
        if let failure, failure.knownCode == .timerAlreadyRunning, await resolveAlreadyRunning(requested: requested) { return }
        if let failure, failure != .cancelled { onOutcome?(.failed) }
        await load()
        if let failure { error = failure }
    }
}

/// H5: UI-agnostic description of the "Fortführen" offer, so iPhone, iPad, Mac and Watch decide identically when to ask about the gap.
public struct ContinueOffer: Sendable, Equatable {
    public let segmentId: UUID
    public let kind: SegmentKind
    public let endedAt: Date

    public init?(segment: Segment) {
        guard let ended = segment.endedAt else { return nil }
        self.segmentId = segment.id; self.kind = segment.kind; self.endedAt = ended
    }

    public func gap(now: Date = .now) -> TimeInterval { max(0, now.timeIntervalSince(endedAt)) }
    /// Longer than `TodayStore.longContinueGap`: the user chooses between "Fortführen (Lücke zählt mit)" and "Neu starten".
    public func isLongGap(now: Date = .now) -> Bool { gap(now: now) > Self.longGap }
    public static let longGap: TimeInterval = 15 * 60
}
