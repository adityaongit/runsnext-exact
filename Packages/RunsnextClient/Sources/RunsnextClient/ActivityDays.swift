import Foundation

/// Activity grouped by the day it happened, newest day first and newest event first within a
/// day. Both apps show Activity in these groups.
public struct ActivityDay: Identifiable, Equatable {
    public let day: Date
    public let events: [ActivityEvent]
    public var id: Date { day }

    public static func group(_ events: [ActivityEvent], calendar: Calendar = .current) -> [ActivityDay] {
        Dictionary(grouping: events) { calendar.startOfDay(for: $0.occurredAt) }
            .map { day, events in
                ActivityDay(day: day, events: events.sorted {
                    $0.occurredAt == $1.occurredAt ? $0.id < $1.id : $0.occurredAt > $1.occurredAt
                })
            }
            .sorted { $0.day > $1.day }
    }
}
