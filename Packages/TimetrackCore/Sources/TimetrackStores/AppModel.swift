import Foundation
import Observation
import TimetrackCore

/// Session and environment for all screens. One instance per app; platform views read it from the environment.
@MainActor
@Observable
public final class AppModel {
    public enum Phase: Equatable, Sendable {
        case restoring
        case signedOut
        /// Credentials are stored but the server could not be reached.
        case offline
        /// Signed in through a recovery path; only passkey setup is allowed server-side.
        case recoveryRestricted
        case signedIn
    }

    public private(set) var phase: Phase = .restoring {
        didSet { if phase != oldValue { onPhaseChange?(oldValue, phase) } }
    }
    public private(set) var account: Account?
    public private(set) var serverURL: URL?
    public private(set) var modules = ModuleSwitches()
    public private(set) var workModel: WorkModel?
    public private(set) var today: TodayStore?
    public private(set) var timeList: TimeListStore?
    /// Q1: entries that need a look ("n zu prüfen").
    public private(set) var review: ReviewStore?
    /// SG1: the "Storniert" bin.
    public private(set) var cancelled: CancelledStore?
    /// Created only while the `planning` module is on.
    public private(set) var planning: PlanningStore?
    public private(set) var calendar: CalendarStore?
    /// P14: APNs registration of this device for the signed-in account (nil without `pushIdentity`, e.g. on the watch).
    public private(set) var push: PushRegistrationStore?
    /// P14: what this build is for APNs (platform, environment, bundle ID). Set by the app target before the first restore.
    public var pushIdentity: PushIdentity?
    /// P14: last device token the system handed out (hex); kept here because it can arrive before sign-in.
    public private(set) var pushToken: String?
    public private(set) var isBusy = false
    /// Session state of clients that start from stored credentials (`restoreFast`); kept in step on all paths.
    public private(set) var lifecycle = SessionLifecycle()
    public var lastError: TimetrackError?
    /// SEC-A: the server ended the session while the app was in use (recovery or passkey revocation on another device, idle timeout).
    /// The sign-in screen explains it; cleared by the next sign-in or an explicit sign-out.
    public private(set) var sessionEnded = false
    /// Backend version data for "Über Timetrack" (`GET /system/info`); loaded on demand by `refreshSystemInfo()`.
    public private(set) var systemInfo: SystemInfoState = .idle

    /// Account-level accent / colour scheme: reconciles the local cache with the account (see `AppearanceSync`).
    public let appearance: AppearanceSync

    private let auth: AuthService
    private var context: AuthContext?

    /// Forwarded to every store created after sign-in: user-initiated results (start/stop/save/delete/failure), never loads.
    /// The app target maps it to haptics (see `TTHaptics.handle`).
    public var onOutcome: StoreOutcomeHandler?

    /// Compact-client launch settings (watch): when set, `restore()` shows stored content first and validates in the background.
    public struct FastLaunch: Sendable {
        public let snapshot: @Sendable () -> WidgetSnapshot?
        public let queue: TimerActionQueue?
        public init(snapshot: @escaping @Sendable () -> WidgetSnapshot?, queue: TimerActionQueue?) {
            self.snapshot = snapshot
            self.queue = queue
        }
    }

    public var fastLaunch: FastLaunch?
    /// Shared queue for timer actions initiated by the app, intents, and automation on iOS.
    public var actionQueue: TimerActionQueue?
    /// Every phase change, synchronously and in order (a window-less app cannot rely on `onChange` of a view; see `SignOutCleanup`).
    @ObservationIgnored public var onPhaseChange: (@MainActor (_ old: Phase, _ new: Phase) -> Void)?
    /// Forwarded to the fast-launch today store (`TodayStore.onChange`).
    public var onTodayChanged: (@MainActor () -> Void)?

    public init(auth: AuthService, appearance: AppearanceSync = AppearanceSync()) {
        self.auth = auth
        self.appearance = appearance
    }

    private func forwardOutcome(_ outcome: StoreOutcome) { onOutcome?(outcome) }

    public var dayCalendar: DayCalendar {
        DayCalendar(timeZone: workModel?.timeZone ?? TimeZone(identifier: "Europe/Berlin") ?? .current)
    }

    public func isEnabled(_ module: ModuleKey) -> Bool { modules.isEnabled(module) }

    /// The signed-in API client (nil while signed out); used by feature stores that live outside the model (L2: location automation).
    public var apiClient: APIClient? { context?.client }

    /// Review finding 5: owner token of the events this account writes into device calendars (server + account, hashed).
    public var calendarOwner: String? {
        guard let client = context?.client, let id = account?.id else { return nil }
        return EntryMarker.owner(server: client.baseURL, accountId: id)
    }

    // MARK: - Lifecycle

    /// HG1: entry point of the root view's `.task`. That task starts again whenever the scene's root view is created anew (scene
    /// reconnect), and `restore()` would first switch to `.restoring` and tear down the whole signed-in UI (tab hierarchy, every
    /// store) only to build it again. A model that is already signed in (or restricted) keeps its state; a signed-out or offline one
    /// retries; two runs never overlap.
    public func restoreIfNeeded() async {
        guard phase != .signedIn, phase != .recoveryRestricted, !restoreInFlight else { return }
        restoreInFlight = true
        defer { restoreInFlight = false }
        await restore()
    }

    private var restoreInFlight = false

    public func restore() async {
        if let fastLaunch { return await restoreFast(fastLaunch) }
        phase = .restoring
        switch await auth.restore() {
        case .signedIn(let context): await adopt(context)
        case .signedOut:
            serverURL = await auth.serverURL
            phase = .signedOut
        case .offline(let url):
            serverURL = url
            phase = .offline
        }
    }

    public func signInWithRecovery(serverInput: String, method: RecoveryMethod, handle: String, proof: String) async {
        await run { auth in
            let url = try AuthService.normalizeServerURL(serverInput)
            return try await auth.signInWithRecovery(server: url, method: method, handle: handle, proof: proof)
        }
    }

    public func signInWithPasskey(serverInput: String) async {
        await run { auth in try await auth.signInWithPasskey(server: try AuthService.normalizeServerURL(serverInput)) }
    }

    /// Development-only sign-in with a copied session cookie value.
    public func signInWithSessionCookie(serverInput: String, cookie: String) async {
        await run { auth in try await auth.signInWithSessionCookie(server: try AuthService.normalizeServerURL(serverInput), cookieValue: cookie) }
    }

    /// AUD3-A: keeps the account card in step after the display name was saved on the profile page.
    public func applyDisplayName(_ name: String) {
        guard let account else { return }
        self.account = Account(id: account.id, handle: account.handle, displayName: name, role: account.role, preferences: account.preferences)
    }

    /// AUD3-A: a fresh passkey sign-in on the current server (the server asks for one before e-mail changes, new passkeys and the like,
    /// 403 `reauth_required`). Replaces the session in place; returns the failure, nil on success (a cancelled prompt is reported too).
    public func reauthenticate() async -> TimetrackError? {
        guard let url = serverURL else { return .invalidServerURL }
        guard let accountId = account?.id else { return .api(status: 401, code: "unauthorized", message: "not signed in") }
        isBusy = true
        defer { isBusy = false }
        do {
            await adopt(try await auth.reauthenticate(server: url, accountId: accountId))
            return nil
        } catch let error as TimetrackError {
            return error
        } catch {
            return .cancelled
        }
    }

    /// AUD3-A: adds a passkey from the settings (the session stays as it is). Returns the failure, nil on success.
    public func registerAdditionalPasskey(name: String?) async -> TimetrackError? {
        guard let client = context?.client else { return .api(status: 401, code: "unauthorized", message: "not signed in") }
        do {
            try await auth.registerAdditionalPasskey(client: client, name: name)
            return nil
        } catch let error as TimetrackError {
            return error
        } catch {
            return .cancelled
        }
    }

    public func addPasskey(name: String?) async {
        guard let context else { return }
        await run { auth in try await auth.addPasskey(context: context, name: name) }
    }

    /// Session handed over from another device (watch). Stores it and validates it against the server.
    public func adoptHandedOverSession(server: URL, cookie: String) async {
        await auth.importSession(server: server, cookieValue: cookie)
        await restore()
    }

    /// The other device signed out; forget the local session without contacting the server.
    public func discardSessionLocally(expired: Bool = false) async {
        lifecycle.apply(expired ? .serverRejected : .handoffSignedOut)
        await auth.discardSession()
        reset(to: .signedOut)
    }

    public func signOut() async {
        sessionEnded = false
        await push?.unregister() // P14: the session is still valid here, so the server forgets this device before the cookie goes
        await auth.signOut()
        reset(to: .signedOut)
    }

    public func forgetServer() async {
        sessionEnded = false
        await push?.unregister()
        await auth.forgetServer()
        serverURL = nil
        reset(to: .signedOut)
    }

    private func run(_ operation: @Sendable (AuthService) async throws -> AuthContext) async {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        do {
            await adopt(try await operation(auth))
        } catch let error as TimetrackError {
            lastError = error
        } catch {
            lastError = .cancelled
        }
    }

    // MARK: - Fast launch (watch, A12)

    /// Stored credentials make the app usable at once: stores are created from the stored client and the cached snapshot, then the
    /// session check and the first "today" load run IN PARALLEL (one round trip). Modules, work model and preferences follow.
    /// A network failure keeps the app usable (actions are queued); only a 401 signs out.
    private func restoreFast(_ launch: FastLaunch) async {
        if today == nil { phase = .restoring }
        guard let client = await auth.optimisticClient() else {
            serverURL = await auth.serverURL
            lifecycle.apply(.noCredentials)
            phase = .signedOut
            return
        }
        lifecycle.apply(.credentialsFound)
        serverURL = client.baseURL
        if let stale = today, stale.client !== client {
            // Review finding 4: a session for another server (watch handover) gets a new client; the old store would keep
            // reading and acting on the previous server. Detach it and build a fresh one.
            stale.onChange = nil
            stale.onOutcome = nil
            today = nil
        }
        if today == nil {
            let snapshot = launch.snapshot()
            let zone = snapshot.flatMap { TimeZone(identifier: $0.timeZone) } ?? TimeZone(identifier: "Europe/Berlin") ?? .current
            let store = TodayStore(client: client, calendar: DayCalendar(timeZone: zone), queue: launch.queue)
            store.seed(snapshot: snapshot)
            store.onChange = { [weak self] in self?.onTodayChanged?() }
            store.onOutcome = { [weak self] in self?.forwardOutcome($0) }
            today = store
            await store.restorePending()
        }
        phase = .signedIn
        await revalidate()
    }

    /// The network is back (Mac): a launch without network retries the sign-in, a signed-in app reloads today. Both send what waits.
    public func connectivityReturned() async {
        if phase == .offline { await restoreIfNeeded() } else { await today?.load() }
    }

    /// Re-checks the session and reloads today (launch, app activation, connectivity back). Safe to call often.
    public func revalidate() async {
        guard let today, !validating else { return }
        validating = true
        defer { validating = false }
        async let loaded: Void = today.load(deferAccount: true)
        // Modules and work model start as soon as the session answers, in parallel with the balance that `load` fetches after the day.
        let outcome = await auth.validate()
        switch outcome {
        case .signedIn(let context):
            lifecycle.apply(.validated)
            await finishFastRestore(context)
        case .signedOut:
            sessionEnded = true
            lifecycle.apply(.serverRejected)
            reset(to: .signedOut)
        case .offline:
            lifecycle.apply(.networkFailed)
        }
        _ = await loaded
    }

    private var validating = false

    private func finishFastRestore(_ context: AuthContext) async {
        self.context = context
        account = context.session.account
        guard !context.session.recovery else {
            reset(to: .recoveryRestricted)
            return
        }
        await context.client.setModuleDisabledHandler { [weak self] in Task { @MainActor in await self?.refreshModules() } }
        await installSessionGuard(context.client)
        // X4: bind the fast-launch queue to this account; foreign entries are purged, the optimistic store learns its account.
        if let queue = fastLaunch?.queue {
            await queue.bind(accountId: context.session.account.id)
            today?.accountId = context.session.account.id
            await today?.restorePending()
        }
        async let statuses = try? context.client.listModules()
        async let models = try? context.client.listWorkModels()
        modules = ModuleSwitches(await statuses ?? [])
        workModel = await models?.current()
        // Not needed for the first frame: sync of the account appearance.
        await appearance.connect(accountId: context.session.account.id, service: context.client,
                                 serverPreferences: context.session.account.preferences, canWrite: true)
        if let zone = workModel?.timeZone, zone != today?.timeZone, let launch = fastLaunch {
            // The cached zone was wrong (first launch or the work model changed): rebuild with the right day boundaries.
            let store = TodayStore(client: context.client, calendar: dayCalendar, queue: launch.queue, accountId: context.session.account.id)
            store.onChange = { [weak self] in self?.onTodayChanged?() }
            store.onOutcome = { [weak self] in self?.forwardOutcome($0) }
            today = store
            await store.restorePending()
            await store.load(deferAccount: true)
        }
        if !modules.isEnabled(.planning) { planning = nil; calendar = nil }
    }

    /// SEC-A: any 401 outside `/auth/` makes the app check the session once. When the server confirms it is gone, the app signs out
    /// cleanly (stored cookie deleted, stores released), so nothing keeps polling with a dead session. Other 401 causes change nothing.
    private func installSessionGuard(_ client: APIClient) async {
        await client.setUnauthorizedHandler { [weak self] in Task { @MainActor in await self?.sessionRejectedByServer() } }
    }

    private var sessionCheckInFlight = false

    public func sessionRejectedByServer() async {
        guard phase == .signedIn || phase == .recoveryRestricted, !sessionCheckInFlight, !validating else { return }
        sessionCheckInFlight = true
        defer { sessionCheckInFlight = false }
        guard case .signedOut = await auth.validate() else { return }
        guard phase == .signedIn || phase == .recoveryRestricted else { return }
        sessionEnded = true
        lifecycle.apply(.serverRejected)
        reset(to: .signedOut)
    }

    private func adopt(_ context: AuthContext) async {
        self.context = context
        account = context.session.account
        serverURL = context.client.baseURL
        // Recovery sessions may read but not write preferences (403): they only apply them.
        await appearance.connect(accountId: context.session.account.id, service: context.client,
                                 serverPreferences: context.session.account.preferences, canWrite: !context.session.recovery)
        guard !context.session.recovery else {
            phase = .recoveryRestricted
            return
        }
        await context.client.setModuleDisabledHandler { [weak self] in
            Task { @MainActor in await self?.refreshModules() }
        }
        await installSessionGuard(context.client)
        sessionEnded = false
        async let statuses = try? context.client.listModules()
        async let models = try? context.client.listWorkModels()
        modules = ModuleSwitches(await statuses ?? [])
        workModel = await models?.current()
        let client = context.client
        let calendar = dayCalendar
        // X4: fence first. Entries of another account are purged before this account's stores can deliver anything.
        await actionQueue?.bind(accountId: context.session.account.id)
        let todayStore = TodayStore(client: client, calendar: calendar, queue: actionQueue, accountId: context.session.account.id)
        let timeListStore = TimeListStore(client: client, calendar: calendar)
        todayStore.onOutcome = { [weak self] in self?.forwardOutcome($0) }
        timeListStore.onOutcome = { [weak self] in self?.forwardOutcome($0) }
        let reviewStore = ReviewStore(client: client, calendar: calendar)
        reviewStore.onOutcome = { [weak self] in self?.forwardOutcome($0) }
        review = reviewStore
        let cancelledStore = CancelledStore(client: client)
        cancelledStore.onOutcome = { [weak self] in self?.forwardOutcome($0) }
        cancelled = cancelledStore
        today = todayStore
        await todayStore.restorePending()
        timeList = timeListStore
        makePlanningStores(client: client, enabled: modules.isEnabled(.planning))
        makePushStore(client: client, accountId: context.session.account.id)
        phase = .signedIn
        Task { await today?.load() }
    }

    // MARK: - Push (P14)

    private func makePushStore(client: APIClient, accountId: UUID) {
        guard let identity = pushIdentity else { push = nil; return }
        let store = PushRegistrationStore(client: client, accountId: accountId, identity: identity)
        push = store
        if let pushToken { Task { await store.setToken(pushToken) } }
    }

    /// The system delivered a device token (`didRegisterForRemoteNotifications`); registers it as soon as an account is signed in.
    public func setPushToken(_ hex: String) {
        pushToken = hex.lowercased()
        if let push { Task { await push.setToken(hex) } }
    }

    public func pushTokenRequestFailed(_ message: String) { push?.tokenRequestFailed(message) }

    /// A silent push (`content-available`) says something changed on the server: reload what the screens show. Quick, read-only,
    /// returns whether anything could be refreshed. Does nothing while signed out.
    @discardableResult
    public func refreshAfterPush() async -> Bool {
        guard phase == .signedIn else { return false }
        async let a: Void = today?.load() ?? ()
        async let b: Void = timeList?.load() ?? ()
        async let c: Void = { _ = await review?.load() }()
        async let d: Void = planning?.load() ?? ()
        async let e: Void = calendar?.load() ?? ()
        _ = await (a, b, c, d, e)
        return true
    }

    /// P13: the connected backend knows plan blocks (API 0.35.0). False until the version data is loaded or on an old/unknown backend.
    public var planBlocksSupported: Bool { PlanBlocks.isSupported(apiVersion: systemInfo.info?.backend.apiVersion) }

    /// Loads the backend version data. Failures (old backend: 404) leave the section with the app version only.
    public func refreshSystemInfo() async {
        guard let client = context?.client else { systemInfo = .unavailable; return }
        if systemInfo == .idle { systemInfo = .loading }
        do {
            systemInfo = .loaded(try await client.getSystemInfo())
        } catch {
            systemInfo = .unavailable
        }
    }

    /// Re-reads the current work model (after a correction in "Arbeitsmodell"); days and balances reload with their screens.
    public func reloadWorkModel() async {
        guard let client = context?.client, let models = try? await client.listWorkModels() else { return }
        workModel = models.current()
    }

    public func refreshModules() async {
        guard let context, let statuses = try? await context.client.listModules() else { return }
        modules = ModuleSwitches(statuses)
        if !modules.isEnabled(.planning) {
            planning = nil
            calendar = nil
        } else if planning == nil {
            makePlanningStores(client: context.client, enabled: true)
        }
    }

    private func makePlanningStores(client: APIClient, enabled: Bool) {
        guard enabled else {
            planning = nil
            calendar = nil
            return
        }
        let planning = PlanningStore(client: client, calendar: dayCalendar)
        let calendarStore = CalendarStore(client: client, calendar: dayCalendar)
        // Both screens show the same absences: a change in one refreshes the other.
        planning.onAbsencesChanged = { [weak calendarStore] in Task { await calendarStore?.load() } }
        calendarStore.onAbsencesChanged = { [weak planning] in Task { await planning?.load() } }
        planning.onOutcome = { [weak self] in self?.forwardOutcome($0) }
        calendarStore.onOutcome = { [weak self] in self?.forwardOutcome($0) }
        self.planning = planning
        self.calendar = calendarStore
    }

    private func reset(to phase: Phase) {
        if phase == .signedOut, !lifecycle.isSignedOut { lifecycle.apply(.userSignedOut) }
        // X4: the account's waiting actions leave with it. Compare-and-clear by account, so a late cleanup never touches the next account.
        if let leaving = account?.id {
            for queue in [actionQueue, fastLaunch?.queue].compactMap({ $0 }) { Task { await queue.release(accountId: leaving) } }
        }
        appearance.disconnect()
        context = nil
        account = nil
        today = nil
        timeList = nil
        review = nil
        cancelled = nil
        planning = nil
        calendar = nil
        push = nil
        workModel = nil
        modules = ModuleSwitches()
        systemInfo = .idle
        self.phase = phase
    }
}
