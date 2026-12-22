import XCTest
@testable import SDImporterCore

final class NamingEngineTests: XCTestCase {
    private var tempDir: URL!
    private var detector: DuplicateDetector!
    private var calendar: Calendar!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SDImporterNamingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        detector = DuplicateDetector(historyURL: tempDir.appendingPathComponent("history.json"))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        calendar = cal
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, _ s: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    private func makeItem(name: String, kind: MediaKind, date: Date) -> MediaItem {
        MediaItem(
            url: tempDir.appendingPathComponent("src/\(name)"),
            kind: kind,
            fileSize: 100,
            captureDate: date,
            cameraModel: "ILCE-7M4",
            fingerprint: "fp-\(name)"
        )
    }

    func testPerSecondSequenceResetsAndRawJpgAlign() {
        let t1 = makeDate(2026, 12, 22, 19, 46, 55)
        let t2 = makeDate(2026, 12, 22, 19, 46, 56)

        let shot1 = MediaShot(
            id: "1",
            rawFile: makeItem(name: "DSC0001.ARW", kind: .raw, date: t1),
            stillFile: makeItem(name: "DSC0001.JPG", kind: .still, date: t1),
            captureDate: t1,
            originalStem: "DSC0001",
            cameraModel: "ILCE-7M4"
        )
        let shot2 = MediaShot(
            id: "2",
            stillFile: makeItem(name: "DSC0002.JPG", kind: .still, date: t1),
            captureDate: t1,
            originalStem: "DSC0002",
            cameraModel: "ILCE-7M4"
        )
        let shot3 = MediaShot(
            id: "3",
            stillFile: makeItem(name: "DSC0003.JPG", kind: .still, date: t2),
            captureDate: t2,
            originalStem: "DSC0003",
            cameraModel: "ILCE-7M4"
        )

        let dest = tempDir.appendingPathComponent("dest", isDirectory: true)
        let settings = ImportSettings(destinationPath: dest.path)
        let engine = NamingEngine(calendar: calendar)
        let plan = engine.buildPlan(shots: [shot1, shot2, shot3], settings: settings, duplicateDetector: detector)

        let paths = plan.operations.map { $0.destinationURL.path.replacingOccurrences(of: dest.path + "/", with: "") }
        XCTAssertEqual(paths, [
            "2026-12-22/2026-12-22-19-46-55-0001.arw",
            "2026-12-22/2026-12-22-19-46-55-0001.jpg",
            "2026-12-22/2026-12-22-19-46-55-0002.jpg",
            "2026-12-22/2026-12-22-19-46-56-0001.jpg"
        ])
    }

    func testSubfoldersAndDNGKeepOriginal() {
        let t1 = makeDate(2026, 12, 22, 10, 0, 0)
        let shot = MediaShot(
            id: "1",
            rawFile: makeItem(name: "DSC0010.ARW", kind: .raw, date: t1),
            stillFile: makeItem(name: "DSC0010.JPG", kind: .still, date: t1),
            captureDate: t1,
            originalStem: "DSC0010",
            cameraModel: "ILCE-7M4"
        )

        let dest = tempDir.appendingPathComponent("dest", isDirectory: true)
        let settings = ImportSettings(
            destinationPath: dest.path,
            convertToDNG: true,
            dngRetentionMode: .keepOriginalSubfolder,
            separateSubfolders: true
        )

        let engine = NamingEngine(calendar: calendar)
        let plan = engine.buildPlan(shots: [shot], settings: settings, duplicateDetector: detector)

        XCTAssertEqual(plan.operations.count, 2)
        let rawOp = plan.operations[0]
        let jpgOp = plan.operations[1]

        XCTAssertTrue(rawOp.destinationURL.path.hasSuffix("2026-12-22/RAW/2026-12-22-10-00-00-0001.dng"))
        XCTAssertTrue(jpgOp.destinationURL.path.hasSuffix("2026-12-22/JPG/2026-12-22-10-00-00-0001.jpg"))

        if case .convertToDNG(let keepURL) = rawOp.action {
            XCTAssertTrue(keepURL?.path.hasSuffix("2026-12-22/original/2026-12-22-10-00-00-0001.arw") == true)
        } else {
            XCTFail("Expected convertToDNG action")
        }
    }

    func testCollisionAvoidanceIncrementsSequence() throws {
        let t1 = makeDate(2026, 12, 22, 10, 0, 0)
        let dest = tempDir.appendingPathComponent("dest", isDirectory: true)
        let existingDir = dest.appendingPathComponent("2026-12-22", isDirectory: true)
        try FileManager.default.createDirectory(at: existingDir, withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: existingDir.appendingPathComponent("2026-12-22-10-00-00-0001.jpg"))

        let shot = MediaShot(
            id: "1",
            stillFile: makeItem(name: "DSC0099.JPG", kind: .still, date: t1),
            captureDate: t1,
            originalStem: "DSC0099",
            cameraModel: nil
        )
        let settings = ImportSettings(destinationPath: dest.path)
        let engine = NamingEngine(calendar: calendar)
        let plan = engine.buildPlan(shots: [shot], settings: settings, duplicateDetector: detector)

        XCTAssertTrue(plan.operations[0].destinationURL.path.hasSuffix("2026-12-22/2026-12-22-10-00-00-0002.jpg"))
    }
}
