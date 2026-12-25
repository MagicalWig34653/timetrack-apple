import Foundation

/// Presentation rules of the week overview; pure so they can be unit tested.
public enum WeekOverview {
    /// True for a week with nothing to show: no work, no marks, no plan.
    public static func isEmpty(_ days: [TimeWeekDay]) -> Bool {
        days.allSatisfy { $0.segmentsCount == 0 && $0.creditSeconds == 0 && $0.plannedSeconds == nil && ($0.mark == .work || $0.mark == .off) }
    }

    /// Days that are not plain work days, in the order vacation, sick, school, holiday (for the one-line sentence).
    public static func noteworthy(_ summary: TimeWeekSummary) -> [(mark: WeekMark, count: Double)] {
        var result: [(WeekMark, Double)] = []
        if summary.vacationDays > 0 { result.append((.vacation, summary.vacationDays)) }
        if summary.sickDays > 0 { result.append((.sick, Double(summary.sickDays))) }
        if summary.schoolDays > 0 { result.append((.school, Double(summary.schoolDays))) }
        if summary.holidayDays > 0 { result.append((.holiday, Double(summary.holidayDays))) }
        return result
    }

    /// Planned versus actual hours of the whole week; nil when no day has a plan.
    public static func planComparison(_ days: [TimeWeekDay]) -> (planned: Int, actual: Int)? {
        guard days.contains(where: { $0.plannedSeconds != nil }) else { return nil }
        return (days.compactMap(\.plannedSeconds).reduce(0, +), days.reduce(0) { $0 + $1.hoursSeconds })
    }
}
