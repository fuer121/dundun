import Foundation
import XCTest
@testable import SquatCore

final class MotionProfileStoreTests: XCTestCase {
    private func makeStore() throws -> MotionProfileStore {
        let name = UUID().uuidString
        let directory = URL.temporaryDirectory.appending(path: name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        return MotionProfileStore(file: directory.appending(path: "profile.json"), defaults: defaults)
    }

    func testMigratesLegacyCalibrationAndRestoresItWithoutPreferences() throws {
        let store = try makeStore()
        XCTAssertNil(try store.load())
        let baseline = MotionProfile(depth: 0.47, duration: 1.72)
        store.defaults.set(try JSONEncoder().encode(baseline), forKey: "motionProfile.v1")
        XCTAssertEqual(try store.load()?.depth, baseline.depth)
        store.defaults.removeObject(forKey: "motionProfile.v1")
        let reopened = MotionProfileStore(file: store.file, defaults: store.defaults)
        XCTAssertEqual(try reopened.load()?.duration, baseline.duration)
        try reopened.save(MotionProfile(depth: 0.51, duration: 2.1))
        XCTAssertEqual(try store.load()?.depth, 0.51)
    }

    func testUnreadableProfileIsNotMistakenForFirstLaunchOrOverwritten() throws {
        let store = try makeStore()
        try store.save(MotionProfile(depth: 0.36, duration: 2))
        let unreadable = Data("invalid".utf8)
        try unreadable.write(to: store.file)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(try Data(contentsOf: store.file), unreadable)
    }
}
