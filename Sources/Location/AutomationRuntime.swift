import BackgroundTasks
import Foundation
import SwiftUI
import TimetrackCore
import TimetrackStores
import TimetrackDesign
import UIKit

/// Process-wide wiring of the location automation: the engine, the CoreLocation layer and background wake-ups.
/// One shared instance so that region callbacks (also on a background launch) and App Intents use the same state and queue.
@MainActor
final class AutomationRuntime {
    static let shared = AutomationRuntime()
    nonisolated static let refreshTaskIdentifier = "de.linolaske.timetrack.automation.refresh"
    private static let moduleKey = "automation.moduleEnabled"

    let engine: AutomationEngine
    let service: LocationService
    let secrets: SecretStore
    /// HG1: the same object as `secrets`; `start()` warms it off the main thread so main-actor reads never query the Keychain.
    private let cachedSecrets: CachedSecretStore
    private(set) var store: AutomationStore?
    private var checkTask: Task<Void, Never>?
    private var started = false
    private var lastPlanKey = ""
    private var storeChangedHandler: (() -> Void)?

    private init() {
        #if targetEnvironment(simulator)
        // Unsigned simulator builds have no Keychain access; UserDefaults stand in (never used on a device).
        let base: SecretStore = SimulatorSecretStore()
        #else
        let base: SecretStore = KeychainSecretStore()
        #endif
        // HG1: a synchronous Keychain query (XPC to securityd) on the main actor showed up in a runloop hang report.
        let cached = CachedSecretStore(base, cachedKeys: AutomationSecretKey.all)
        let secrets: SecretStore = cached
        cachedSecrets = cached
        let service = LocationService()
        self.secrets = secrets
        self.service = service
        let directory = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        let folder = directory.appendingPathComponent("Automation", isDirectory: true)
        let queue = AutomationEventQueue(storage: FileBlobStorage(url: folder.appendingPathComponent("queue.json")))
        let deviceId = Self.deviceId(secrets)
        engine = AutomationEngine(
            storage: FileBlobStorage(url: folder.appendingPathComponent("state.json")), queue: queue, location: service, deviceId: deviceId,
            senderFactory: {
                guard let server = secrets.read(SecretKey.serverURL), let url = URL(string: server),
                      let token = secrets.read(AutomationSecretKey.deviceToken) else { return nil }
                return DeviceTokenEventSender(baseURL: url, token: token, transport: URLSessionTransport())
            },
            leaveStop: AppLeaveStopActions())
    }

    /// Stable, non-personal name of this installation for the server (`ios-` plus six hex characters).
    private static func deviceId(_ secrets: SecretStore) -> String {
        if let existing = secrets.read(AutomationSecretKey.deviceId) { return existing }
        let id = "ios-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)).lowercased()
        secrets.write(id, for: AutomationSecretKey.deviceId)
        return id
    }

    var deviceId: String { secrets.read(AutomationSecretKey.deviceId) ?? "ios" }

    /// Whether the server-side `automation` module is on. Persisted so that a background launch before sign-in respects it.
    var moduleEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.moduleKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.moduleKey) }
    }

    // MARK: - Lifecycle

    /// Call once at launch (also for background launches caused by a region event). Registers the refresh task, restores
    /// monitoring from the cached places and checks pending arrivals. No network is needed for any of this.
    func start() {
        guard !started else { return }
        started = true
        let warm = cachedSecrets
        Task.detached(priority: .utility) { warm.prefetch() } // HG1: Keychain reads off the main thread
        Self.registerRefreshTask()
        service.onWake = { [weak self] wake in Task { await self?.handle(wake) } }
        service.onStatusChange = { [weak self] status in
            self?.store?.status = status
            Task { await self?.replan(force: true) }
        }
        Task {
            await replan(force: true)
            await engine.evaluate()
            await scheduleChecks()
        }
        #if DEBUG
        runSimulatedRegionScript()
        #endif
    }

    /// Registers the launch handler. This must be `nonisolated`: a closure formed in a `@MainActor` context inherits that
    /// isolation, and BackgroundTasks calls it on a background queue, where the Swift 6 runtime isolation check traps
    /// (`_dispatch_assert_queue_fail`, builds 26 and 31). The handler hops to the main actor explicitly instead.
    private nonisolated static func registerRefreshTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskIdentifier, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            let completion = BackgroundTaskCompletion(task)
            task.expirationHandler = { completion.expire() }
            let work = Task { @MainActor in
                await Self.shared.runRefresh()
                completion.finish(success: !Task.isCancelled)
            }
            completion.attach(work)
        }
    }

    #if DEBUG
    /// Simulator only: the iOS 27 simulator does not deliver region events, so a script injects them into the real pipeline
    /// (filter, queue, sender, one-shot fix from `simctl location`). Format: `TT_SIM_REGION=enter:<placeId>@0,exit:<placeId>@45`
    /// (seconds after launch). `enter:<placeId>@0~900` dates the event 900 s back; `check@5` runs the due checks, `inside:none@3` is the launch reconcile with
    /// no region reported as containing the device (the wake-up behind TestFlight feedback AAR2jbmkh2BBjIlZrK5s3lU).
    /// Not compiled into release builds.
    private func runSimulatedRegionScript() {
        guard let script = ProcessInfo.processInfo.environment["TT_SIM_REGION"] else { return }
        NSLog("TT sim script: %@", script)
        for item in script.split(separator: ",") {
            let parts = item.split(separator: "@")
            let action = parts[0].split(separator: ":")
            guard parts.count == 2, !action.isEmpty else { continue }
            let timing = parts[1].split(separator: "~")
            guard let delay = Double(timing[0]) else { continue }
            if action[0] == "check" { // a wake-up that runs the due checks (visit / significant change)
                Task {
                    try? await Task.sleep(for: .seconds(delay))
                    NSLog("TT sim event check")
                    await handle(.visit)
                }
                continue
            }
            guard action.count == 2 else { continue }
            let back = timing.count > 1 ? Double(timing[1]) ?? 0 : 0
            if action[0] == "inside" {
                Task {
                    try? await Task.sleep(for: .seconds(delay))
                    NSLog("TT sim event inside (no region contains the device)")
                    await handle(.inside([]))
                }
                continue
            }
            guard let id = UUID(uuidString: String(action[1])) else { continue }
            let entering = action[0] == "enter"
            Task {
                try? await Task.sleep(for: .seconds(delay))
                NSLog("TT sim event %@", entering ? "enter" : "exit")
                let date = Date().addingTimeInterval(-back)
                await handle(entering ? .enter(id, date) : .exit(id, date))
            }
        }
    }
    #endif

    func attach(_ store: AutomationStore) {
        self.store = store
        store.status = service.status
        store.onConfigurationChanged = { [weak self] in
            TimetrackShortcuts.updateAppShortcutParameters() // one App Shortcut per place
            Task { await self?.replan(force: true); await self?.scheduleChecks() }
        }
    }

    /// One store per signed-in client (the settings page and the background refresh share it).
    func store(for client: APIClient) -> AutomationStore {
        if let store, storeClient === client { return store }
        #if targetEnvironment(simulator)
        secrets.write(client.baseURL.absoluteString, for: SecretKey.serverURL)
        #endif
        let created = AutomationStore(client: client, engine: engine, secrets: secrets, deviceName: deviceId)
        created.onOutcome = { TTHaptics.handle($0) }
        storeClient = client
        attach(created)
        return created
    }

    private var storeClient: APIClient?

    /// Keeps the on-device place cache current (sign-in, foreground), so a background launch knows the places without a network.
    /// Also creates the device token when places have automation on but this device has none yet (e.g. modes set in the web app).
    func refreshPlaces(using client: APIClient?) async {
        guard moduleEnabled, let client else { return }
        await store(for: client).load()
        await replan(force: false)
    }

    /// The account is gone (sign-out): stop watching, forget cached places and queued events, delete the local token.
    func signedOut() async {
        await LeaveStopNotification.removeAll() // review finding 8: no stop question of the previous account stays answerable
        await engine.clearAll()
        secrets.delete(AutomationSecretKey.deviceToken)
        secrets.delete(AutomationSecretKey.deviceTokenId)
        await replan(force: true)
    }

    func foregrounded() {
        Task {
            await engine.evaluate()
            await replan(force: false)
            await scheduleChecks()
            await store?.refreshFromEngine()
            NotificationCenter.default.post(name: .ttTimerChangedExternally, object: nil) // U3: events were delivered, the server may have started a timer
        }
    }

    // MARK: - Wake-ups

    private func handle(_ wake: LocationService.Wake) async {
        switch wake {
        case .enter(let id, let date): await engine.regionEntered(id, at: date)
        case .exit(let id, let date): await engine.regionExited(id, at: date)
        case .moved(let point):
            await engine.setLastKnown(point)
            await replan(force: false)
            await engine.evaluate()
        case .visit: await engine.evaluate()
        case .inside(let ids): await engine.reconcile(insidePlaceIds: ids)
        }
        await scheduleChecks()
        await store?.refreshFromEngine()
        NotificationCenter.default.post(name: .ttTimerChangedExternally, object: nil) // U3
    }

    /// Applies the monitored-region plan. Skipped when nothing relevant changed (a significant change is frequent).
    func replan(force: Bool) async {
        let snapshot = await engine.snapshot
        let plan = PlaceMonitorPlanner.plan(places: snapshot.places, near: snapshot.lastKnown)
        let enabled = snapshot.config.enabled && moduleEnabled
        let key = enabled.description + plan.monitored.map { "\($0.id)\($0.monitoringRadius)\($0.center?.latitude ?? 0)\($0.center?.longitude ?? 0)" }.joined()
        guard force || key != lastPlanKey else { return }
        lastPlanKey = key
        service.apply(plan: plan, enabled: enabled)
        store?.status = service.status
    }

    /// Pending arrivals are checked (a) in this process after the dwell time if the app stays alive, and (b) by the system's
    /// background refresh, whose timing iOS decides (the earliest begin date is only a lower bound).
    func scheduleChecks() async {
        checkTask?.cancel()
        guard let due = await engine.nextDueDate() else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskIdentifier)
            return
        }
        // An arrival that is overdue but still unresolved (fast device, no fix) is retried with a back-off, never in a tight loop.
        let target = due > Date() ? due : Date().addingTimeInterval(5 * 60)
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = target
        try? BGTaskScheduler.shared.submit(request)
        checkTask = Task { [engine, weak self] in
            let wait = max(target.timeIntervalSinceNow, 1)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            await engine.evaluate()
            await self?.scheduleChecks()
            await self?.store?.refreshFromEngine()
        }
    }

    private func runRefresh() async {
        await engine.evaluate()
        await scheduleChecks()
    }
}

#if targetEnvironment(simulator)
/// Simulator-only secret store (see `AutomationRuntime.init`).
struct SimulatorSecretStore: SecretStore {
    private var defaults: UserDefaults { .standard }
    func read(_ key: String) -> String? { defaults.string(forKey: "sim.secret." + key) }
    func write(_ value: String, for key: String) { defaults.set(value, forKey: "sim.secret." + key) }
    func delete(_ key: String) { defaults.removeObject(forKey: "sim.secret." + key) }
}
#endif
