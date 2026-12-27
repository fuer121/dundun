import Foundation

struct Workout: Codable, Equatable, Identifiable {
    let id: UUID
    let startedAt: Date
    let duration: TimeInterval
    let count: Int
    let detected: Int
    let confidence: Double?

    var isValid: Bool {
        startedAt.timeIntervalSince1970.isFinite && duration > 0 && duration <= 86_400
            && (1...99_999).contains(count) && (0...99_999).contains(detected)
            && (confidence.map { (0...1).contains($0) } ?? true)
    }
}

extension TimeInterval {
    var clockText: String {
        let seconds = Int(max(0, self))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct TrainingHistory {
    let calendar: Calendar
    private let byDay: [Date: [Workout]]

    init(_ workouts: [Workout], calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
        byDay = Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.startedAt) }
    }

    func sessions(on day: Date) -> [Workout] {
        byDay[calendar.startOfDay(for: day)] ?? []
    }

    func days(inMonthOf day: Date) -> [Date?] {
        guard let month = calendar.dateInterval(of: .month, for: day),
              let range = calendar.range(of: .day, in: .month, for: day) else { return [] }
        let padding = (calendar.component(.weekday, from: month.start) + 5) % 7
        return Array(repeating: nil, count: padding) + range.map {
            calendar.date(byAdding: .day, value: $0 - 1, to: month.start)
        }
    }

    func week(around day: Date) -> [Date] {
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return (0..<7).compactMap {
            calendar.date(byAdding: .day, value: $0 - offset, to: calendar.startOfDay(for: day))
        }
    }
}
