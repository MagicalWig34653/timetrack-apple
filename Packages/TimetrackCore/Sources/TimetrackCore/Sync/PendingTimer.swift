import Foundation

/// What the server would say once the waiting start/stop actions arrive: the loaded running entry and today's entries with the
/// actions applied on top (oldest first). A start books nothing while a timer runs, exactly like the server (409).
public enum PendingTimer {
    /// Entries of a waiting start carry the action's event id and version 0: the server does not know them yet.
    public static func applying(_ pending: [QueuedTimerAction], running: Segment?, segments: [Segment]) -> (running: Segment?, segments: [Segment]) {
        var running = running
        var segments = segments
        for action in pending {
            switch action.command {
            case .start(let kind):
                guard running == nil else { continue }
                running = waiting(action, kind: kind, placeId: action.placeId)
                segments.append(running!)
            case .resume(let target):
                guard running == nil else { continue }
                running = waiting(action, kind: target.kind, placeId: target.placeId)
                segments.append(running!)
            case .stop:
                guard let stopped = running else { continue }
                if let index = segments.firstIndex(where: { $0.id == stopped.id }) { segments[index] = ended(stopped, at: action.queuedAt) }
                running = nil
            }
        }
        return (running, segments)
    }

    private static func waiting(_ action: QueuedTimerAction, kind: SegmentKind, placeId: UUID?) -> Segment {
        Segment(id: action.id, kind: kind, placeId: placeId, startedAt: action.queuedAt, version: 0)
    }

    private static func ended(_ segment: Segment, at end: Date) -> Segment {
        Segment(id: segment.id, kind: segment.kind, placeId: segment.placeId, startedAt: segment.startedAt, endedAt: max(end, segment.startedAt),
                rawStartedAt: segment.rawStartedAt, source: segment.source, note: segment.note, version: segment.version,
                voided: segment.voided, needsReview: segment.needsReview, revisions: segment.revisions)
    }
}
