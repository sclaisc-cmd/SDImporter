import Foundation

public enum DNGConverterError: LocalizedError {
    case converterNotFound(String)
    case conversionFailed(exitCode: Int32, message: String)
    case outputMissing(URL)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .converterNotFound(let path):
            return "搵唔到 Adobe DNG Converter：\(path)"
        case .conversionFailed(let code, let message):
            return "DNG 轉換失敗（code \(code)）：\(message)"
        case .outputMissing(let url):
            return "DNG 輸出檔案唔存在或係空檔：\(url.lastPathComponent)"
        case .cancelled:
            return "轉換已取消"
        }
    }
}

public protocol DNGConverting {
    func isAvailable(at path: String) -> Bool
    func convert(
        sourceURL: URL,
        destinationURL: URL,
        converterPath: String,
        compression: DNGCompression
    ) throws
    func cancelCurrent()
}

public final class AdobeDNGConverter: DNGConverting {
    private let fileManager: FileManager
    private let lock = NSLock()
    private var currentProcess: Process?

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func isAvailable(at path: String) -> Bool {
        fileManager.isExecutableFile(atPath: path)
    }

    public func convert(
        sourceURL: URL,
        destinationURL: URL,
        converterPath: String,
        compression: DNGCompression
    ) throws {
        guard isAvailable(at: converterPath) else {
            throw DNGConverterError.converterNotFound(converterPath)
        }

        let outputDir = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: converterPath)

        var args: [String] = []
        switch compression {
        case .losslessCompressed:
            args.append("-c")
        case .uncompressed:
            args.append("-u")
        }
        args.append(contentsOf: [
            "-p1",
            "-fl",
            "-d", outputDir.path,
            "-o", destinationURL.lastPathComponent,
            sourceURL.path
        ])
        process.arguments = args

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = Pipe()

        lock.lock()
        currentProcess = process
        lock.unlock()

        defer {
            lock.lock()
            currentProcess = nil
            lock.unlock()
        }

        try process.run()
        process.waitUntilExit()

        if process.terminationReason == .uncaughtSignal {
            throw DNGConverterError.cancelled
        }

        if process.terminationStatus != 0 {
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errString = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "未知錯誤"
            throw DNGConverterError.conversionFailed(exitCode: process.terminationStatus, message: errString)
        }

        guard let attrs = try? fileManager.attributesOfItem(atPath: destinationURL.path),
              let size = attrs[.size] as? NSNumber,
              size.int64Value > 0 else {
            throw DNGConverterError.outputMissing(destinationURL)
        }
    }

    public func cancelCurrent() {
        lock.lock()
        let proc = currentProcess
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}
