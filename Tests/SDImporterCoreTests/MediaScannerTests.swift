import XCTest
@testable import SDImporterCore

final class MediaScannerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SDImporterScannerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testPairsRawAndJpgAndIgnoresHiddenFiles() throws {
        let dcim = tempDir.appendingPathComponent("DCIM/100MSDCF", isDirectory: true)
        try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)

        try Data("raw".utf8).write(to: dcim.appendingPathComponent("DSC0001.ARW"))
        try Data("jpg".utf8).write(to: dcim.appendingPathComponent("DSC0001.JPG"))
        try Data("hidden".utf8).write(to: dcim.appendingPathComponent("._DSC0001.ARW"))
        try Data("solo".utf8).write(to: dcim.appendingPathComponent("DSC0002.JPG"))
        try Data("video".utf8).write(to: dcim.appendingPathComponent("CLIP0001.MP4"))

        let scanner = MediaScanner()
        let shotsWithVideo = scanner.scan(sourceURL: tempDir, includeVideos: true)
        XCTAssertEqual(shotsWithVideo.count, 3)

        let paired = shotsWithVideo.first { $0.originalStem == "DSC0001" }
        XCTAssertNotNil(paired)
        XCTAssertTrue(paired?.isRawPlusStillPair == true)
        XCTAssertEqual(paired?.rawFile?.originalFilename, "DSC0001.ARW")
        XCTAssertEqual(paired?.stillFile?.originalFilename, "DSC0001.JPG")

        let shotsWithoutVideo = scanner.scan(sourceURL: tempDir, includeVideos: false)
        XCTAssertEqual(shotsWithoutVideo.count, 2)
    }
}
