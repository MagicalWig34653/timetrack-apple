import Foundation
import Testing
@testable import TimetrackCore
@testable import TimetrackStores

/// The one correction rule shared by iPhone, iPad and Mac: which fields of an edited entry are sent.
@MainActor
@Suite struct SegmentDraftTests {
    let calendar = DayCalendar(timeZone: TimeZone(identifier: "Europe/Berlin")!)

    func segment(ended: Bool = true, note: String? = "Büro") -> Segment {
        var segment = try! JSONCoding.makeDecoder().decode(Segment.self, from: Data(Fixtures.segmentJSON.utf8))
        segment.endedAt = ended ? segment.startedAt.addingTimeInterval(7200) : nil
        segment.note = note
        return segment
    }

    @Test func untouchedDraftSendsNoFields() {
        let entry = segment()
        var draft = SegmentDraft(segment: entry)
        draft.reason = "  Tippfehler  "
        #expect(draft.correction(for: entry) == SegmentCorrection(reason: "Tippfehler"))
    }

    @Test func onlyChangedFieldsAreSent() {
        let entry = segment()
        var draft = SegmentDraft(segment: entry)
        draft.start = entry.startedAt.addingTimeInterval(-900)
        draft.end = entry.startedAt.addingTimeInterval(3600)
        draft.kind = .travel
        draft.note = " Kunde \n"
        draft.reason = "Korrektur"
        #expect(draft.correction(for: entry) == SegmentCorrection(
            startedAt: draft.start, endedAt: draft.end, kind: .travel, note: "Kunde", reason: "Korrektur"))
    }

    @Test func openEntryKeepsNoEndUntilOneIsSwitchedOn() {
        let entry = segment(ended: false, note: nil)
        var draft = SegmentDraft(segment: entry)
        #expect(!draft.hasEnd)
        #expect(draft.end == entry.startedAt.addingTimeInterval(3600))
        #expect(draft.correction(for: entry).endedAt == nil)
        #expect(draft.correction(for: entry).note == nil)
        draft.hasEnd = true
        #expect(draft.correction(for: entry).endedAt == draft.end)
    }

    @Test func reviewDefaultsFillEndAndReason() {
        let entry = segment(ended: false)
        let proposed = entry.startedAt.addingTimeInterval(1800)
        let draft = SegmentDraft(segment: entry, endDefault: proposed, reasonDefault: "Geprüft")
        #expect(draft.hasEnd)
        #expect(draft.end == proposed)
        #expect(draft.reason == "Geprüft")
        // A closed entry keeps its own end.
        let closed = segment()
        #expect(SegmentDraft(segment: closed, endDefault: proposed).end == closed.endedAt)
    }

    @Test func validityNeedsOrderedTimesAndAReasonForCorrections() {
        let entry = segment()
        var draft = SegmentDraft(segment: entry)
        #expect(!draft.isValid(for: entry))
        draft.reason = "   "
        #expect(!draft.isValid(for: entry))
        draft.reason = "x"
        #expect(draft.isValid(for: entry))
        draft.end = draft.start
        #expect(!draft.isValid(for: entry))
        draft.hasEnd = false
        #expect(draft.isValid(for: entry))
    }

    @Test func newEntryStartsAsAWorkingDayInTheModelZoneAndNeedsNoReason() {
        var draft = SegmentDraft(day: "2026-10-16", calendar: calendar)
        #expect(draft.start == calendar.instant(day: "2026-10-16", hour: 8, minute: 0))
        #expect(draft.end == calendar.instant(day: "2026-10-16", hour: 16, minute: 0))
        #expect(draft.isValid(for: nil))
        #expect(draft.input == SegmentInput(kind: .work, startedAt: draft.start, endedAt: draft.end))
        draft.hasEnd = false
        draft.note = "  "
        #expect(draft.input == SegmentInput(kind: .work, startedAt: draft.start))
    }

    @Test func saveCorrectsAnExistingEntryAndCreatesANewOne() async throws {
        let transport = MockTransport()
        let entry = segment()
        transport.enqueue("PATCH /api/v1/time/segments/\(entry.id.uuidString.lowercased())", body: Fixtures.segmentJSON)
        transport.enqueue("GET /api/v1/time/days", body: "[]")
        transport.enqueue("POST /api/v1/time/segments", body: Fixtures.segmentJSON)
        transport.enqueue("GET /api/v1/time/days", body: "[]")
        let store = TimeListStore(client: Fixtures.client(transport), calendar: calendar)
        var draft = SegmentDraft(segment: entry)
        draft.reason = "Korrektur"
        #expect(await store.save(draft, for: entry))
        #expect(await store.save(SegmentDraft(day: "2026-10-16", calendar: calendar), for: nil))
        #expect(transport.requests(matching: "PATCH /api/v1/time/segments/\(entry.id.uuidString.lowercased())").count == 1)
        #expect(transport.requests(matching: "POST /api/v1/time/segments").count == 1)
    }
}
