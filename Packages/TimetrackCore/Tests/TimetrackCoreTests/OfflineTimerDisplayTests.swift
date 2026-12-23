import Foundation
import Testing
@testable import TimetrackCore
@testable import TimetrackStores

/// Card 72ADCBE9: a start or stop pressed without network shows at once (iPhone, iPad, Mac read `running` and `segments`),
/// and pressing again books nothing twice.
@MainActor @Suite struct OfflineTimerDisplayTests {
    private let calendar = DayCalendar(timeZone: TimeZone(identifier: "Europe/Berlin")!)

    private func dayPath() -> String { "GET /api/v1/time/days/\(calendar.day(for: .now))" }

    /// A store that has loaded once (timer of the fixture running, or idle) and then lost the network for every call.
    private func offlineStore(running: Bool) async -> (TodayStore, MockTransport, TimerActionQueue) {
        let transport = MockTransport()
        if running { transport.enqueue("GET /api/v1/time/timer", body: Fixtures.segmentJSON) }
        else { transport.enqueue("GET /api/v1/time/timer", status: 200, body: "null") }
        transport.enqueue("GET /api/v1/time/account", body: Fixtures.accountBalanceJSON)
        transport.enqueue(dayPath(), body: Fixtures.dayJSON)
        let queue = TimerActionQueue(fileURL: nil)
        let store = TodayStore(client: Fixtures.client(transport), calendar: calendar, queue: queue)
        await store.load()
        for key in ["GET /api/v1/time/timer", "GET /api/v1/time/account", dayPath()] { transport.set(key, error: .notConnectedToInternet) }
        for key in ["POST /api/v1/time/timer/start", "POST /api/v1/time/timer/stop"] { transport.set(key, error: .notConnectedToInternet) }
        return (store, transport, queue)
    }

    @Test func offlineStopShowsAStoppedTimerAtOnce() async {
        let (store, _, _) = await offlineStore(running: true)
        #expect(store.running != nil)
        await store.stop()
        #expect(store.running == nil)
        #expect(!store.segments.contains { $0.isRunning })
    }

    @Test func offlineStartShowsARunningTimerAtOnce() async {
        let (store, _, _) = await offlineStore(running: false)
        await store.start(kind: .work)
        #expect(store.running?.kind == .work)
        #expect(store.segments.contains { $0.id == store.running?.id })
        #expect(store.isAwaitingDelivery)
    }

    @Test func secondPressBooksNothingTwice() async {
        let (store, _, queue) = await offlineStore(running: false)
        await store.start(kind: .work)
        await store.start(kind: .work)
        #expect(await queue.count == 1)
        await store.stop()
        await store.stop()
        #expect(await queue.count == 2)
        #expect(store.running == nil)
    }

    @Test func doubleTapWhileTheRequestIsInFlightBooksOnce() async {
        let (store, transport, queue) = await offlineStore(running: false)
        let gate = transport.hold("POST /api/v1/time/timer/start")
        let first = Task { await store.start(kind: .work) }
        while transport.requests(matching: "POST /api/v1/time/timer/start").isEmpty { await Task.yield() }
        // Visible before the request has failed.
        #expect(store.running != nil)
        let second = Task { await store.start(kind: .work) }
        gate.release()
        await first.value
        await second.value
        #expect(await queue.count == 1)
    }

    @Test func stateStaysAfterTheStopWasDelivered() async {
        let (store, transport, queue) = await offlineStore(running: true)
        await store.stop()
        // The network is back: the delivery first sees the running timer, every later read an idle one.
        transport.set("GET /api/v1/time/timer", body: Fixtures.segmentJSON)
        transport.enqueue("GET /api/v1/time/timer", body: "null")
        transport.set("POST /api/v1/time/timer/stop", body: Fixtures.segmentJSON)
        transport.set("GET /api/v1/time/account", body: Fixtures.accountBalanceJSON)
        transport.set(dayPath(), body: Fixtures.dayJSON)
        await store.drainQueue()
        #expect(await queue.count == 0)
        #expect(store.running == nil)
        #expect(!store.isAwaitingDelivery)
    }

    /// Delivered, but the reload right after it fails: the screen must not fall back to the running timer.
    @Test func stateStaysWhenTheReloadAfterDeliveryFails() async {
        let (store, transport, queue) = await offlineStore(running: true)
        await store.stop()
        transport.set("GET /api/v1/time/timer", body: Fixtures.segmentJSON)
        transport.enqueue("GET /api/v1/time/timer", error: .notConnectedToInternet)
        transport.set("POST /api/v1/time/timer/stop", body: Fixtures.segmentJSON)
        await store.drainQueue()
        #expect(await queue.count == 0)
        #expect(store.running == nil)
    }

    @Test func aWaitingStartCannotBeCorrected() async {
        let (store, transport, _) = await offlineStore(running: false)
        await store.start(kind: .work)
        #expect(await store.correctRunning(SegmentCorrection(kind: .travel, reason: "test")) == false)
        #expect(transport.requests.allSatisfy { $0.httpMethod != "PATCH" })
    }
}
