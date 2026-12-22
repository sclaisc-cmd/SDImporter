#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
MODULE_CACHE="${TMPDIR:-/tmp}/sdimporter-swift-module-cache"
RUNNER_SRC="$BUILD_DIR/test_runner.swift"
RUNNER_BIN="$BUILD_DIR/test_runner"

mkdir -p "$BUILD_DIR" "$MODULE_CACHE"

cat > "$RUNNER_SRC" <<'EOF'
import Foundation
import SDImporterCore

private var passed = 0
private var failed = 0

private func expect(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("FAIL [\(file):\(line)]: \(message)")
    }
}

private final class MockDNGConverter: DNGConverting {
    var shouldFail: Bool = false
    var batchCallCount: Int = 0
    func isAvailable(at path: String) -> Bool { true }
    func convert(sourceURL: URL, destinationURL: URL, converterPath: String, compression: DNGCompression) throws {
        if shouldFail {
            throw DNGConverterError.conversionFailed(exitCode: 1, message: "mock error")
        }
        try FileManager.default.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("fake-dng-content".utf8).write(to: destinationURL)
    }
    func convertBatch(sourceURLs: [URL], outputDirectory: URL, converterPath: String, compression: DNGCompression) throws {
        batchCallCount += 1
        if shouldFail {
            throw DNGConverterError.conversionFailed(exitCode: 1, message: "mock batch error")
        }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        for sourceURL in sourceURLs {
            let stem = sourceURL.deletingPathExtension().lastPathComponent
            let dest = outputDirectory.appendingPathComponent("\(stem).dng")
            try Data("fake-dng-content".utf8).write(to: dest)
        }
    }
    func cancelCurrent() {}
}

let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SDImporterCLI-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

// 1. MediaScanner pairing & hidden file filtering
do {
    let dcim = tempDir.appendingPathComponent("card/DCIM/100MSDCF", isDirectory: true)
    try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)
    try Data("raw".utf8).write(to: dcim.appendingPathComponent("DSC0001.ARW"))
    try Data("jpg".utf8).write(to: dcim.appendingPathComponent("DSC0001.JPG"))
    try Data("hidden".utf8).write(to: dcim.appendingPathComponent("._DSC0001.ARW"))
    try Data("solo".utf8).write(to: dcim.appendingPathComponent("DSC0002.JPG"))
    try Data("video".utf8).write(to: dcim.appendingPathComponent("CLIP0001.MP4"))

    let scanner = MediaScanner()
    let cardRoot = tempDir.appendingPathComponent("card", isDirectory: true)
    let withVid = scanner.scan(sourceURL: cardRoot, includeVideos: true)
    expect(withVid.count == 3, "Expected 3 shots with video, got \(withVid.count)")
    let paired = withVid.first { $0.originalStem == "DSC0001" }
    expect(paired?.isRawPlusStillPair == true, "DSC0001 ARW+JPG should be paired")
    let noVid = scanner.scan(sourceURL: cardRoot, includeVideos: false)
    expect(noVid.count == 2, "Expected 2 shots without video, got \(noVid.count)")
    print("PASS: MediaScanner pairing & filtering")
}

// 2. NamingEngine per-second burst sequence, RAW+JPG alignment, subfolders, collision avoidance
do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    let t1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 19, minute: 46, second: 55))!
    let t2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 19, minute: 46, second: 56))!
    let det = DuplicateDetector(historyURL: tempDir.appendingPathComponent("h1.json"))

    func makeItem(_ name: String, _ kind: MediaKind, _ date: Date) -> MediaItem {
        MediaItem(url: tempDir.appendingPathComponent("s/\(name)"), kind: kind, fileSize: 100, captureDate: date, cameraModel: "ILCE-7M4", fingerprint: "fp-\(name)")
    }

    let shot1 = MediaShot(id: "1", rawFile: makeItem("DSC0001.ARW", .raw, t1), stillFile: makeItem("DSC0001.JPG", .still, t1), captureDate: t1, originalStem: "DSC0001", cameraModel: "ILCE-7M4")
    let shot2 = MediaShot(id: "2", stillFile: makeItem("DSC0002.JPG", .still, t1), captureDate: t1, originalStem: "DSC0002", cameraModel: "ILCE-7M4")
    let shot3 = MediaShot(id: "3", stillFile: makeItem("DSC0003.JPG", .still, t2), captureDate: t2, originalStem: "DSC0003", cameraModel: "ILCE-7M4")

    let dest = tempDir.appendingPathComponent("dest1", isDirectory: true)
    let plan = NamingEngine(calendar: cal).buildPlan(shots: [shot1, shot2, shot3], settings: ImportSettings(destinationPath: dest.path), duplicateDetector: det)
    let rels = plan.operations.map { $0.destinationURL.path.replacingOccurrences(of: dest.path + "/", with: "") }
    expect(rels == [
        "2026-12-22/2026-12-22-19-46-55-0001.arw",
        "2026-12-22/2026-12-22-19-46-55-0001.jpg",
        "2026-12-22/2026-12-22-19-46-55-0002.jpg",
        "2026-12-22/2026-12-22-19-46-56-0001.jpg"
    ], "Unexpected naming paths: \(rels)")

    let dest2 = tempDir.appendingPathComponent("dest2", isDirectory: true)
    let subSettings = ImportSettings(destinationPath: dest2.path, convertToDNG: true, dngRetentionMode: .keepOriginalSubfolder, separateSubfolders: true)
    let subPlan = NamingEngine(calendar: cal).buildPlan(shots: [shot1], settings: subSettings, duplicateDetector: det)
    expect(subPlan.operations[0].destinationURL.path.hasSuffix("2026-12-22/RAW/2026-12-22-19-46-55-0001.dng"), "DNG subfolder path mismatch")
    expect(subPlan.operations[1].destinationURL.path.hasSuffix("2026-12-22/JPG/2026-12-22-19-46-55-0001.jpg"), "JPG subfolder path mismatch")
    if case .convertToDNG(let keepURL) = subPlan.operations[0].action {
        expect(keepURL?.path.hasSuffix("2026-12-22/original/2026-12-22-19-46-55-0001.arw") == true, "Original backup path mismatch")
    } else {
        expect(false, "Expected convertToDNG action")
    }

    let existingDir = dest.appendingPathComponent("2026-12-22", isDirectory: true)
    try FileManager.default.createDirectory(at: existingDir, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: existingDir.appendingPathComponent("2026-12-22-19-46-55-0001.jpg"))
    let colPlan = NamingEngine(calendar: cal).buildPlan(shots: [shot2], settings: ImportSettings(destinationPath: dest.path), duplicateDetector: det)
    expect(colPlan.operations[0].destinationURL.path.hasSuffix("2026-12-22/2026-12-22-19-46-55-0002.jpg"), "Collision avoidance should increment sequence")
    print("PASS: NamingEngine burst sequence, alignment, subfolders & collision avoidance")
}

// 3. DuplicateDetector persistence & clear
do {
    let historyURL = tempDir.appendingPathComponent("h2.json")
    let f = tempDir.appendingPathComponent("IMG_0001.JPG")
    let d = Data("photo-data".utf8)
    try d.write(to: f)
    let fp = DuplicateDetector.computeFingerprint(for: f, fileSize: Int64(d.count))
    let det = DuplicateDetector(historyURL: historyURL)
    expect(!det.isDuplicate(fp), "New file should not be duplicate")
    det.markImported(fp)
    let reloaded = DuplicateDetector(historyURL: historyURL)
    expect(reloaded.isDuplicate(fp), "Persisted fingerprint should be duplicate")
    reloaded.clearHistory()
    expect(!reloaded.isDuplicate(fp), "Cleared history should not match")
    print("PASS: DuplicateDetector persistence & clear")
}

// 4. ImportEngine: DNG + keep ./original + delete source, failure preserves source, duplicate skipped
do {
    let src = tempDir.appendingPathComponent("esrc", isDirectory: true)
    let dst = tempDir.appendingPathComponent("edst", isDirectory: true)
    try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
    let det = DuplicateDetector(historyURL: tempDir.appendingPathComponent("h3.json"))

    let raw1 = src.appendingPathComponent("DSC0001.ARW")
    let b1 = Data("raw-1".utf8)
    try b1.write(to: raw1)
    let dng1 = dst.appendingPathComponent("2026-12-22/2026-12-22-10-00-00-0001.dng")
    let orig1 = dst.appendingPathComponent("2026-12-22/original/2026-12-22-10-00-00-0001.arw")
    let mockBatch = MockDNGConverter()
    let raw1b = src.appendingPathComponent("DSC0001B.ARW")
    let b1b = Data("raw-1b".utf8)
    try b1b.write(to: raw1b)
    let dng1b = dst.appendingPathComponent("2026-12-22/2026-12-22-10-00-00-0002.dng")
    let orig1b = dst.appendingPathComponent("2026-12-22/original/2026-12-22-10-00-00-0002.arw")
    let plan1Batch = ImportPlan(
        operations: [
            PlannedFileOperation(shotID: "1", source: MediaItem(url: raw1, kind: .raw, fileSize: Int64(b1.count), captureDate: Date(), cameraModel: nil, fingerprint: "fp1"), destinationURL: dng1, action: .convertToDNG(keepOriginalAt: orig1)),
            PlannedFileOperation(shotID: "1b", source: MediaItem(url: raw1b, kind: .raw, fileSize: Int64(b1b.count), captureDate: Date(), cameraModel: nil, fingerprint: "fp1b"), destinationURL: dng1b, action: .convertToDNG(keepOriginalAt: orig1b))
        ],
        shotCount: 2, pairedShotCount: 0, videoCount: 0, duplicateCount: 0
    )
    let s1 = ImportEngine(dngConverter: mockBatch, duplicateDetector: det).execute(
        plan: plan1Batch,
        settings: ImportSettings(destinationPath: dst.path, convertToDNG: true, dngRetentionMode: .keepOriginalSubfolder, deleteSourceAfterImport: true)
    ) { _ in }
    expect(mockBatch.batchCallCount == 1, "Expected 1 batch call for 2 RAW files, got \(mockBatch.batchCallCount)")
    expect(s1.isCleanSuccess && s1.deletedSourceCount == 2, "Success batch import should delete verified sources")
    expect(FileManager.default.fileExists(atPath: dng1.path) && FileManager.default.fileExists(atPath: dng1b.path), "Both DNG outputs must exist")
    expect(FileManager.default.fileExists(atPath: orig1.path) && FileManager.default.fileExists(atPath: orig1b.path), "Both original backups must exist")
    expect(!FileManager.default.fileExists(atPath: raw1.path) && !FileManager.default.fileExists(atPath: raw1b.path), "Both source RAWs should be deleted after verification")

    // Failure case
    let raw2 = src.appendingPathComponent("DSC0002.ARW")
    let b2 = Data("raw-2".utf8)
    try b2.write(to: raw2)
    let mockFail = MockDNGConverter()
    mockFail.shouldFail = true
    let plan2 = ImportPlan(
        operations: [PlannedFileOperation(shotID: "2", source: MediaItem(url: raw2, kind: .raw, fileSize: Int64(b2.count), captureDate: Date(), cameraModel: nil, fingerprint: "fp2"), destinationURL: dst.appendingPathComponent("fail.dng"), action: .convertToDNG(keepOriginalAt: nil))],
        shotCount: 1, pairedShotCount: 0, videoCount: 0, duplicateCount: 0
    )
    let s2 = ImportEngine(dngConverter: mockFail, duplicateDetector: det).execute(
        plan: plan2,
        settings: ImportSettings(destinationPath: dst.path, convertToDNG: true, deleteSourceAfterImport: true)
    ) { _ in }
    expect(!s2.isCleanSuccess && s2.deletedSourceCount == 0, "Failed conversion must not delete source")
    expect(FileManager.default.fileExists(atPath: raw2.path), "Source RAW must be preserved on failure")

    // Duplicate skipped case
    let jpg3 = src.appendingPathComponent("DSC0003.JPG")
    try Data("dup".utf8).write(to: jpg3)
    let plan3 = ImportPlan(
        operations: [PlannedFileOperation(shotID: "3", source: MediaItem(url: jpg3, kind: .still, fileSize: 3, captureDate: Date(), cameraModel: nil, fingerprint: "fp3"), destinationURL: dst.appendingPathComponent("dup.jpg"), action: .skipDuplicate)],
        shotCount: 1, pairedShotCount: 0, videoCount: 0, duplicateCount: 1
    )
    let s3 = ImportEngine(dngConverter: MockDNGConverter(), duplicateDetector: det).execute(
        plan: plan3,
        settings: ImportSettings(destinationPath: dst.path, deleteSourceAfterImport: true)
    ) { _ in }
    expect(s3.skippedDuplicateCount == 1 && s3.deletedSourceCount == 0, "Skipped duplicate must not be deleted")
    expect(FileManager.default.fileExists(atPath: jpg3.path), "Skipped duplicate source must remain")
    print("PASS: ImportEngine DNG conversion, ./original retention, safe deletion & failure preservation")
}

print("\nSummary: \(passed) assertions passed, \(failed) failed.")
if failed > 0 { exit(1) }
EOF

swiftc -target arm64-apple-macos13.0 \
    -sdk "$SDK_PATH" \
    -module-cache-path "$MODULE_CACHE" \
    -I "$BUILD_DIR" \
    -L "$BUILD_DIR" \
    -lSDImporterCore \
    -Xlinker -rpath -Xlinker "$BUILD_DIR" \
    -o "$RUNNER_BIN" \
    "$RUNNER_SRC"

"$RUNNER_BIN"
