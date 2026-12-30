import Foundation

/// Both devices replace the entire snapshot. A missing file is a first launch;
/// a damaged or inaccessible file must never be replaced with an empty archive.
struct WorkoutArchiveFile {
    let url: URL

    func read() throws -> WorkoutArchive {
        do {
            return try JSONDecoder().decode(WorkoutArchive.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return WorkoutArchive()
        }
    }

    func write(_ archive: WorkoutArchive) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(archive).write(to: url, options: .atomic)
    }
}
