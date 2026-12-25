import Foundation
import Testing
@testable import TimetrackCore
@testable import TimetrackStores

/// The one correction rule shared by iPhone, iPad and Mac: which fields of an edited entry are sent.
@MainActor
@Suite struct SegmentFormTests {
    let calendar = DayCalendar(timeZone: TimeZone(identifier: "Europe/Berlin")!)

    func segment(ended: Bool = true, note: String? = "Büro") -> Segment {
        var segment = try! JSONCoding.makeDecoder().decode(Segment.self, from: Data(Fixtures.segmentJSON.utf8))
        segment.endedAt = ended ? segment.startedAt.addingTimeInterval(7200) : nil
        segment.note = note
        return segment
    }

    @Test func untouchedDraftSendsNoFields() {
        let entry = segment()
        var form = SegmentForm(segment: entry)
        form.reason = "  Tippfehler  "
        #expect(form.correction(for: entry) == SegmentCorrection(reason: "Tippfehler"))
    }

    @Test func onlyChangedFieldsAreSent() {
        let entry = segment()
        var form = SegmentForm(segment: entry)
        form.start = entry.startedAt.addingTimeInterval(-900)
        form.end = entry.startedAt.addingTimeInterval(3600)
        form.kind = .travel
        form.note = " Kunde \n"
        form.reason = "Korrektur"
        #expect(form.correction(for: entry) == SegmentCorrection(
            startedAt: form.start, endedAt: form.end, kind: .travel, note: "Kunde", reason: "Korrektur"))
    }

    @Test func openEntryKeepsNoEndUntilOneIsSwitchedOn() {
        let entry = segment(ended: false, note: nil)
        var form = SegmentForm(segment: entry)
        #expect(!form.hasEnd)
        #expect(form.end == entry.startedAt.addingTimeInterval(3600))
        #expect(form.correction(for: entry).endedAt == nil)
        #expect(form.correction(for: entry).note == nil)
        form.hasEnd = true
        #expect(form.correction(for: entry).endedAt == form.end)
    }

    @Test func reviewDefaultsFillEndAndReason() {
        let entry = segment(ended: false)
        let proposed = entry.startedAt.addingTimeInterval(1800)
        let form = SegmentForm(segment: entry, endDefault: proposed, reasonDefault: "Geprüft")
        #expect(form.hasEnd)
        #expect(form.end == proposed)
        #expect(form.reason == "Geprüft")
        // A closed entry keeps its own end.
        let closed = segment()
        #expect(SegmentForm(segment: closed, endDefault: proposed).end == closed.endedAt)
    }

    @Test func validityNeedsOrderedTimesAndAReasonForCorrections() {
        let entry = segment()
        var form = SegmentForm(segment: entry)
        #expect(!form.isValid(for: entry))
        form.reason = "   "
        #expect(!form.isValid(for: entry))
        form.reason = "x"
        #expect(form.isValid(for: entry))
        form.end = form.start
        #expect(!form.isValid(for: entry))
        form.hasEnd = false
        #expect(form.isValid(for: entry))
    }

    @Test func newEntryStartsAsAWorkingDayInTheModelZoneAndNeedsNoReason() {
        var form = SegmentForm(day: "2026-10-16", calendar: calendar)
        #expect(form.start == calendar.instant(day: "2026-10-16", hour: 8, minute: 0))
        #expect(form.end == calendar.instant(day: "2026-10-16", hour: 16, minute: 0))
        #expect(form.isValid(for: nil))
        #expect(form.input == SegmentInput(kind: .work, startedAt: form.start, endedAt: form.end))
        form.hasEnd = false
        form.note = "  "
        #expect(form.input == SegmentInput(kind: .work, startedAt: form.start))
    }

    @Test func saveCorrectsAnExistingEntryAndCreatesANewOne() async throws {
        let transport = MockTransport()
        let entry = segment()
        transport.enqueue("PATCH /api/v1/time/segments/\(entry.id.uuidString.lowercased())", body: Fixtures.segmentJSON)
        transport.enqueue("GET /api/v1/time/days", body: "[]")
        transport.enqueue("POST /api/v1/time/segments", body: Fixtures.segmentJSON)
        transport.enqueue("GET /api/v1/time/days", body: "[]")
        let store = TimeListStore(client: Fixtures.client(transport), calendar: calendar)
        var form = SegmentForm(segment: entry)
        form.reason = "Korrektur"
        #expect(await store.save(form, for: entry))
        #expect(await store.save(SegmentForm(day: "2026-10-16", calendar: calendar), for: nil))
        #expect(transport.requests(matching: "PATCH /api/v1/time/segments/\(entry.id.uuidString.lowercased())").count == 1)
        #expect(transport.requests(matching: "POST /api/v1/time/segments").count == 1)
    }
}
