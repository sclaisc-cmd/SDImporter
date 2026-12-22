import XCTest
@testable import SDImporterCore

private final class MockDNGConverter: DNGConverting {
    var shouldFail: Bool = false

    func isAvailable(at path: String) -> Bool { true }

    func convert(
        sourceURL: URL,
        destinationURL: URL,
        converterPath: String,
        compression: DNGCompression
    ) throws {
        if shouldFail {
            throw DNGConverterError.conversionFailed(exitCode: 1, message: "mock error")
        }
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("fake-dng-content".utf8).write(to: destinationURL)
    }

    func cancelCurrent() {}
}

final class ImportEngineTests: XCTestCase {
    private var tempDir: URL!
    private var srcDir: URL!
    private var destDir: URL!
    private var detector: DuplicateDetector!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SDImporterEngineTests-\(UUID().uuidString)", isDirectory: true)
        srcDir = tempDir.appendingPathComponent("src", isDirectory: true)
        destDir = tempDir.appendingPathComponent("dest", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        detector = DuplicateDetector(historyURL: tempDir.appendingPathComponent("history.json"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testConvertDNGKeepOriginalAndDeleteSource() throws {
        let rawURL = srcDir.appendingPathComponent("DSC0001.ARW")
        let rawData = Data("raw-bytes".utf8)
        try rawData.write(to: rawURL)

        let item = MediaItem(
            url: rawURL,
            kind: .raw,
            fileSize: Int64(rawData.count),
            captureDate: Date(),
            cameraModel: nil,
            fingerprint: "fp-raw-1"
        )
        let dngURL = destDir.appendingPathComponent("2026-12-22/2026-12-22-10-00-00-0001.dng")
        let origURL = destDir.appendingPathComponent("2026-12-22/original/2026-12-22-10-00-00-0001.arw")

        let plan = ImportPlan(
            operations: [
                PlannedFileOperation(
                    shotID: "1",
                    source: item,
                    destinationURL: dngURL,
                    action: .convertToDNG(keepOriginalAt: origURL)
                )
            ],
            shotCount: 1,
            pairedShotCount: 0,
            videoCount: 0,
            duplicateCount: 0
        )

        let settings = ImportSettings(
            destinationPath: destDir.path,
            convertToDNG: true,
            dngRetentionMode: .keepOriginalSubfolder,
            deleteSourceAfterImport: true
        )

        let engine = ImportEngine(dngConverter: MockDNGConverter(), duplicateDetector: detector)
        let summary = engine.execute(plan: plan, settings: settings) { _ in }

        XCTAssertTrue(summary.isCleanSuccess)
        XCTAssertEqual(summary.importedCount, 1)
        XCTAssertEqual(summary.convertedDNGCount, 1)
        XCTAssertEqual(summary.retainedOriginalCount, 1)
        XCTAssertEqual(summary.deletedSourceCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dngURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: origURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rawURL.path))
    }

    func testFailedConversionPreservesSourceFile() throws {
        let rawURL = srcDir.appendingPathComponent("DSC0002.ARW")
        let rawData = Data("raw-bytes-2".utf8)
        try rawData.write(to: rawURL)

        let item = MediaItem(
            url: rawURL,
            kind: .raw,
            fileSize: Int64(rawData.count),
            captureDate: Date(),
            cameraModel: nil,
            fingerprint: "fp-raw-2"
        )
        let dngURL = destDir.appendingPathComponent("2026-12-22/2026-12-22-10-00-00-0001.dng")

        let plan = ImportPlan(
            operations: [
                PlannedFileOperation(
                    shotID: "1",
                    source: item,
                    destinationURL: dngURL,
                    action: .convertToDNG(keepOriginalAt: nil)
                )
            ],
            shotCount: 1,
            pairedShotCount: 0,
            videoCount: 0,
            duplicateCount: 0
        )

        let settings = ImportSettings(
            destinationPath: destDir.path,
            convertToDNG: true,
            deleteSourceAfterImport: true
        )

        let mock = MockDNGConverter()
        mock.shouldFail = true
        let engine = ImportEngine(dngConverter: mock, duplicateDetector: detector)
        let summary = engine.execute(plan: plan, settings: settings) { _ in }

        XCTAssertFalse(summary.isCleanSuccess)
        XCTAssertEqual(summary.failedItems.count, 1)
        XCTAssertEqual(summary.deletedSourceCount, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rawURL.path))
    }

    func testSkippedDuplicateIsNotDeleted() throws {
        let jpgURL = srcDir.appendingPathComponent("DSC0003.JPG")
        let data = Data("jpg-dup".utf8)
        try data.write(to: jpgURL)

        let item = MediaItem(
            url: jpgURL,
            kind: .still,
            fileSize: Int64(data.count),
            captureDate: Date(),
            cameraModel: nil,
            fingerprint: "fp-dup"
        )

        let plan = ImportPlan(
            operations: [
                PlannedFileOperation(
                    shotID: "1",
                    source: item,
                    destinationURL: destDir.appendingPathComponent("DSC0003.JPG"),
                    action: .skipDuplicate
                )
            ],
            shotCount: 1,
            pairedShotCount: 0,
            videoCount: 0,
            duplicateCount: 1
        )

        let settings = ImportSettings(
            destinationPath: destDir.path,
            deleteSourceAfterImport: true
        )

        let engine = ImportEngine(dngConverter: MockDNGConverter(), duplicateDetector: detector)
        let summary = engine.execute(plan: plan, settings: settings) { _ in }

        XCTAssertEqual(summary.skippedDuplicateCount, 1)
        XCTAssertEqual(summary.deletedSourceCount, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: jpgURL.path))
    }
}
