import Foundation

enum YtDlpError: LocalizedError {
    case invalidURL
    case processFailed(String)
    case decodeFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid YouTube URL."
        case .processFailed(let message):
            return message
        case .decodeFailed:
            return "Unable to read format information from yt-dlp."
        }
    }
}

final class YtDlpService: @unchecked Sendable {
    func fetchVideoInfo(
        url: String,
        ytDlpPath: String,
        log: (@Sendable (String) -> Void)? = nil
    ) throws -> VideoInfo {
        let args = ["-J", "--no-playlist", url]
        let output = try runAndCapture(arguments: args, ytDlpPath: ytDlpPath, log: log)

        guard let data = output.data(using: .utf8) else {
            throw YtDlpError.decodeFailed
        }
        let decoder = JSONDecoder()
        guard let response = try? decoder.decode(YtDlpJSON.self, from: data) else {
            throw YtDlpError.decodeFailed
        }

        let title = response.title ?? "Untitled"
        let formats = (response.formats ?? []).compactMap { format -> Format? in
            guard let formatId = format.format_id else { return nil }
            let ext = format.ext ?? ""
            let resolution = resolutionText(width: format.width, height: format.height, note: format.format_note)
            let fpsText = format.fps.map { String(Int($0)) } ?? ""
            let type = formatType(vcodec: format.vcodec, acodec: format.acodec)
            let sizeText = sizeOrBitrateText(size: format.filesize ?? format.filesize_approx, tbr: format.tbr, abr: format.abr, vbr: format.vbr)
            return Format(id: formatId, ext: ext, resolution: resolution, fps: fpsText, type: type, sizeText: sizeText)
        }

        return VideoInfo(title: title, formats: formats)
    }

    func startDownload(
        url: String,
        formatId: String,
        outputTemplate: String,
        ytDlpPath: String,
        onOutput: @escaping @Sendable (String) -> Void,
        onTermination: @escaping @Sendable (Int32) -> Void,
        log: (@Sendable (String) -> Void)? = nil
    ) throws -> Process {
        let args = [
            "-f", formatId,
            "-o", outputTemplate,
            "--newline",
            url
        ]

        let process = Process()
        if ytDlpPath.contains("/") {
            process.executableURL = URL(fileURLWithPath: ytDlpPath)
            process.arguments = args
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [ytDlpPath] + args
        }
        log?("Download command: \(process.executableURL?.path ?? "(unknown)")")
        log?("Download args: \(process.arguments?.joined(separator: " ") ?? "")")

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return }
            if let line = String(data: data, encoding: .utf8) {
                onOutput(line)
            }
        }

        process.terminationHandler = { proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            log?("Download process terminated with exit code \(proc.terminationStatus).")
            onTermination(proc.terminationStatus)
        }

        try process.run()
        log?("Download process started (pid \(process.processIdentifier)).")
        return process
    }

    private func runAndCapture(arguments: [String], ytDlpPath: String, log: (@Sendable (String) -> Void)? = nil) throws -> String {
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }

        let process = Process()
        if ytDlpPath.contains("/") {
            process.executableURL = URL(fileURLWithPath: ytDlpPath)
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [ytDlpPath] + arguments
        }

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        log?("Command: \(process.executableURL?.path ?? "(unknown)")")
        log?("Args: \(process.arguments?.joined(separator: " ") ?? "")")
        let outBox = DataBox()
        let errBox = DataBox()
        let ioGroup = DispatchGroup()
        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = stdout.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }
        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = stderr.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }

        do {
            try process.run()
        } catch {
            throw YtDlpError.processFailed("yt-dlp could not be started. Check the path in Settings.")
        }
        log?("Process started (pid \(process.processIdentifier)).")

        let timeoutSeconds: TimeInterval = 120
        let waitGroup = DispatchGroup()
        waitGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            waitGroup.leave()
        }
        let startTime = Date()
        let result = waitGroup.wait(timeout: .now() + timeoutSeconds)
        if result == .timedOut {
            process.terminate()
            throw YtDlpError.processFailed("yt-dlp timed out after \(Int(timeoutSeconds)) seconds.")
        }
        let duration = Date().timeIntervalSince(startTime)
        log?("Process exited in \(String(format: "%.2f", duration))s with code \(process.terminationStatus).")

        _ = ioGroup.wait(timeout: .now() + 5)
        let outData = outBox.data
        let errData = errBox.data
        let outText = String(data: outData, encoding: .utf8) ?? ""
        let errText = String(data: errData, encoding: .utf8) ?? ""
        log?("stdout bytes: \(outData.count), stderr bytes: \(errData.count)")
        if !errText.isEmpty {
            let trimmed = errText.trimmingCharacters(in: .whitespacesAndNewlines)
            let limit = 2000
            let excerpt = trimmed.count > limit ? String(trimmed.prefix(limit)) + "\n…(truncated)" : trimmed
            log?("stderr excerpt:\n\(excerpt)")
        }

        if process.terminationStatus != 0 {
            let message = errText.isEmpty ? "yt-dlp failed to fetch formats." : errText
            throw YtDlpError.processFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return outText
    }

    private func resolutionText(width: Int?, height: Int?, note: String?) -> String {
        if let width, let height {
            return "\(width)x\(height)"
        }
        return note ?? ""
    }

    private func formatType(vcodec: String?, acodec: String?) -> String {
        let v = vcodec ?? ""
        let a = acodec ?? ""
        if v == "none" { return "Audio-Only" }
        if a == "none" { return "Video-Only" }
        if v.isEmpty && a.isEmpty { return "" }
        return "Video+Audio"
    }

    private func sizeOrBitrateText(size: Int64?, tbr: Double?, abr: Double?, vbr: Double?) -> String {
        if let size {
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        let bitrate = tbr ?? vbr ?? abr
        if let bitrate {
            return String(format: "%.0f kbps", bitrate)
        }
        return ""
    }
}
