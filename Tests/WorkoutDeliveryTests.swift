import XCTest
@testable import SquatCore

final class WorkoutDeliveryTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var identity: Ownership.Change { .init(start: start, owner: "A") }

    private func record(id: UUID = UUID(), after seconds: Double = 0, count: Int = 10) -> Workout {
        Workout(id: id, startedAt: start.addingTimeInterval(seconds), duration: 30,
                count: count, detected: 9, confidence: 0.9)
    }

    private func makeFile() -> WorkoutArchiveFile {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return WorkoutArchiveFile(url: folder.appending(path: "workouts.json"))
    }

    func testWatchRetainsPendingUntilReceiptIsDurable() throws {
        let watch = makeFile()
        let workout = record()
        func write(_ next: WorkoutArchive) -> Bool { (try? watch.write(next)) != nil }
        let empty = try watch.read()
        XCTAssertFalse(empty.saveForDelivery(workout, identity: identity) { _ in false })
        XCTAssertTrue(try watch.read().workouts.isEmpty)
        XCTAssertTrue(empty.saveForDelivery(workout, identity: identity, commit: write))
        let pending = try watch.read()
        XCTAssertEqual(pending.workouts, [workout])
        XCTAssertEqual(pending.identities?[workout.id], identity)
        XCTAssertFalse(pending.acknowledge(workout.id) { _ in false })
        XCTAssertEqual(try watch.read().pending, [workout.id])
        XCTAssertTrue(pending.acknowledge(workout.id, commit: write))
        let done = try watch.read()
        XCTAssertTrue(done.pending.isEmpty)
        XCTAssertEqual(done.workouts, [workout])
        func unexpectedWrite(_ next: WorkoutArchive) -> Bool { XCTFail("Must not rewrite the archive"); return false }
        XCTAssertTrue(done.acknowledge(workout.id, commit: unexpectedWrite))
        XCTAssertTrue(done.saveForDelivery(workout, identity: identity, commit: unexpectedWrite))
        XCTAssertFalse(done.saveForDelivery(record(id: workout.id, count: 11), identity: identity, commit: unexpectedWrite))
        XCTAssertFalse(done.saveForDelivery(workout, identity: .init(start: start, owner: "B"), commit: unexpectedWrite))
    }

    func testUnreadableArchiveIsNotAFirstLaunch() throws {
        let file = makeFile()
        try file.write(WorkoutArchive(workouts: [record()]))
        let partial = Data(#"{"workouts":["#.utf8)
        try partial.write(to: file.url)
        XCTAssertThrowsError(try file.read())
        XCTAssertEqual(try Data(contentsOf: file.url), partial)
        XCTAssertThrowsError(try WorkoutArchiveFile(url: file.url.appending(path: "blocked")).write(WorkoutArchive()))
    }
}
