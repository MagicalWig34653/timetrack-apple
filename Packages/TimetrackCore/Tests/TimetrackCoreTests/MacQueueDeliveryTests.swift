import Foundation
import Testing
@testable import TimetrackCore
@testable import TimetrackStores

/// Card 973F1DD2: the Mac has one way to queue and deliver start/stop. A waiting press survives a restart, is sent at launch or
/// when the network returns, and keeps the account that pressed it.
@MainActor
@Suite struct MacQueueDeliveryTests {
    let accountA = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let accountB = UUID(uuidString: "22222222-2222-4222-8222-22222222bbbb")!
    let calendar = DayCalendar(timeZone: TimeZone(identifier: "Europe/Berlin")!)
    let stopKey = "POST /api/v1/time/timer/stop"

    private func queueFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("mac-queue-\(UUID().uuidString).json")
    }

    private func script(_ transport: MockTransport) {
        transport.set("GET /api/v1/auth/session", body: Fixtures.sessionJSON())
        transport.set("GET /api/v1/modules", body: Fixtures.modulesJSON)
        transport.set("GET /api/v1/work-models", body: Fixtures.workModelJSON)
        transport.set("GET /api/v1/time/timer", body: "null")
        transport.set("GET /api/v1/time/account", body: Fixtures.accountBalanceJSON)
        transport.set("GET /api/v1/time/days/\(calendar.day(for: .now))", body: Fixtures.dayJSON)
        transport.set(stopKey, body: Fixtures.segmentJSON)
    }

    private func storedSession() -> InMemorySecretStore {
        let secrets = InMemorySecretStore()
        secrets.write("http://localhost:18090", for: SecretKey.serverURL)
        secrets.write("a", for: SecretKey.sessionCookie)
        return secrets
    }

    private func wait(for condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func stoppedOfflineIsSentAfterTheAppRestarted() async {
        let file = queueFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let offline = MockTransport()
        offline.set(stopKey, error: .notConnectedToInternet)
        let before = TimerActionQueue(fileURL: file, remembersAccount: true)
        await before.bind(accountId: accountA)
        let drain = await before.send(.init(command: .stop, queuedAt: .now), client: Fixtures.client(offline))
        #expect(drain.offline && drain.remaining == 1)

        // Restart: a new queue from the same file, a new model, the network is back.
        let transport = MockTransport()
        script(transport)
        let model = AppModel(auth: AuthService(secrets: storedSession(), transport: transport))
        model.actionQueue = TimerActionQueue(fileURL: file, remembersAccount: true)
        await model.restoreIfNeeded()
        await wait { !transport.requests(matching: stopKey).isEmpty }
        #expect(transport.requests(matching: stopKey).count == 1)
    }

    @Test func launchedWithoutNetworkSendsWhenTheNetworkReturns() async {
        let file = queueFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let before = TimerActionQueue(fileURL: file, remembersAccount: true)
        await before.bind(accountId: accountA)
        await before.enqueue(.init(command: .stop, queuedAt: .now))

        let transport = MockTransport()
        transport.set("GET /api/v1/auth/session", error: .notConnectedToInternet)
        let model = AppModel(auth: AuthService(secrets: storedSession(), transport: transport))
        model.actionQueue = TimerActionQueue(fileURL: file, remembersAccount: true)
        await model.restoreIfNeeded()
        #expect(model.phase == .offline)
        #expect(transport.requests(matching: stopKey).isEmpty)

        script(transport)
        await model.connectivityReturned()
        await wait { !transport.requests(matching: stopKey).isEmpty }
        #expect(model.phase == .signedIn)
        #expect(transport.requests(matching: stopKey).count == 1)
    }

    @Test func signedInModelSendsWaitingPressesWhenTheNetworkReturns() async {
        let transport = MockTransport()
        script(transport)
        let queue = TimerActionQueue(fileURL: nil)
        let model = AppModel(auth: AuthService(secrets: storedSession(), transport: transport))
        model.actionQueue = queue
        await model.restoreIfNeeded()
        // The first load of the sign-in runs on its own; let it finish, or it could be the one that sends.
        await model.today?.load()
        await wait { transport.requests(matching: "GET /api/v1/time/timer").count >= 2 }
        try? await Task.sleep(for: .milliseconds(200))
        await queue.enqueue(.init(command: .stop, queuedAt: .now))
        #expect(transport.requests(matching: stopKey).isEmpty)
        await model.connectivityReturned()
        await wait { !transport.requests(matching: stopKey).isEmpty }
        #expect(transport.requests(matching: stopKey).count == 1)
    }

    @Test func anotherAccountSendsNothingAfterARestart() async {
        let file = queueFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let before = TimerActionQueue(fileURL: file, remembersAccount: true)
        await before.bind(accountId: accountA)

        // Restarted without network: a notification button is pressed before any session is bound.
        let restarted = TimerActionQueue(fileURL: file, remembersAccount: true)
        await restarted.enqueue(.init(command: .stop, queuedAt: .now))
        #expect(await restarted.pending.first?.accountId == accountA)

        let transport = MockTransport()
        script(transport)
        await restarted.bind(accountId: accountB)
        let drain = await restarted.send(.init(command: .start(.work), queuedAt: .now, accountId: accountA), client: Fixtures.client(transport))
        #expect(drain.delivered == 0)
        #expect(transport.requests.isEmpty)
    }
}
