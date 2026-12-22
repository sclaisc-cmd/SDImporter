import XCTest
@testable import SDImporterCore

final class DuplicateDetectorTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SDImporterDupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testPersistsAndClearsFingerprints() throws {
        let historyURL = tempDir.appendingPathComponent("history.json")
        let fileURL = tempDir.appendingPathComponent("IMG_0001.JPG")
        let content = Data("hello photo data".utf8)
        try content.write(to: fileURL)

        let fp = DuplicateDetector.computeFingerprint(for: fileURL, fileSize: Int64(content.count))
        let detector = DuplicateDetector(historyURL: historyURL)
        XCTAssertFalse(detector.isDuplicate(fp))

        detector.markImported(fp)
        XCTAssertTrue(detector.isDuplicate(fp))

        // Reload from disk to confirm persistence.
        let reloaded = DuplicateDetector(historyURL: historyURL)
        XCTAssertTrue(reloaded.isDuplicate(fp))
        XCTAssertEqual(reloaded.count, 1)

        reloaded.clearHistory()
        XCTAssertFalse(reloaded.isDuplicate(fp))
        XCTAssertEqual(reloaded.count, 0)
    }
}
