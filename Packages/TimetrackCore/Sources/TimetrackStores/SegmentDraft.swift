import Foundation
import TimetrackCore

/// The values of the entry editor, shared by iPhone, iPad and Mac: defaults, validity and which fields a correction sends.
/// The views stay per platform.
public struct SegmentDraft: Equatable, Sendable {
    public var kind: SegmentKind
    public var start: Date
    public var end: Date
    public var hasEnd: Bool
    public var note: String
    public var reason: String

    /// Editing an existing entry. An open entry gets no end unless `endDefault` proposes one (review flow).
    public init(segment: Segment, endDefault: Date? = nil, reasonDefault: String? = nil) {
        kind = segment.kind
        start = segment.startedAt
        end = segment.endedAt ?? endDefault ?? segment.startedAt.addingTimeInterval(3600)
        hasEnd = segment.endedAt != nil || endDefault != nil
        note = segment.note ?? ""
        reason = reasonDefault ?? ""
    }

    /// A new entry on `day`: 08:00 to 16:00 in the work model's zone.
    public init(day: LocalDay, calendar: DayCalendar) {
        kind = .work
        start = calendar.instant(day: day, hour: 8, minute: 0) ?? .now
        end = calendar.instant(day: day, hour: 16, minute: 0) ?? .now
        hasEnd = true
        note = ""
        reason = ""
    }

    private var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedReason: String { reason.trimmingCharacters(in: .whitespaces) }

    /// The end must follow the start; a correction of an existing entry also needs a reason.
    public func isValid(for segment: Segment?) -> Bool {
        (!hasEnd || end > start) && (segment == nil || !trimmedReason.isEmpty)
    }

    /// Only changed fields are sent; the backend keeps the raw times and adds a revision with the reason.
    public func correction(for segment: Segment) -> SegmentCorrection {
        SegmentCorrection(
            startedAt: start != segment.startedAt ? start : nil,
            endedAt: hasEnd && end != segment.endedAt ? end : nil,
            kind: kind != segment.kind ? kind : nil,
            note: trimmedNote != (segment.note ?? "") ? trimmedNote : nil,
            reason: trimmedReason)
    }

    public var input: SegmentInput {
        SegmentInput(kind: kind, startedAt: start, endedAt: hasEnd ? end : nil, note: trimmedNote.isEmpty ? nil : trimmedNote)
    }
}

/// Which entry the editor sheet shows: an existing one, or a new one for `day`.
public struct EditorRequest: Identifiable {
    public let id = UUID()
    public let segment: Segment?
    public let day: LocalDay

    public init(segment: Segment?, day: LocalDay) {
        self.segment = segment
        self.day = day
    }
}

extension TimeListStore {
    /// Saves the editor: corrects `segment`, or creates a new entry when there is none.
    public func save(_ draft: SegmentDraft, for segment: Segment?) async -> Bool {
        if let segment { return await correct(segment, draft.correction(for: segment)) }
        return await create(draft.input)
    }
}
