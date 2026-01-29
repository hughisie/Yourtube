import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        VStack(spacing: 16) {
            GroupBox("YouTube URL") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("https://www.youtube.com/watch?v=...", text: $model.urlInput)
                            .textFieldStyle(.roundedBorder)
                        Button("Add to Queue") {
                            model.addUrlToQueue()
                        }
                        .disabled(model.isFetching || model.isDownloading)
                    }

                    HStack {
                        Button("Fetch Formats") {
                            model.fetchFormats()
                        }
                        .disabled(!model.canFetchFormats)

                        Button("Next Video") {
                            model.advanceToNextVideo()
                        }
                        .disabled(!model.canAdvanceToNextVideo)

                        Spacer()
                        Text(model.queueStatusText)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(8)
            }

            GroupBox("Formats") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Filter", selection: $model.filter) {
                            ForEach(FormatFilter.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        Spacer()
                    }

                    Table(model.filteredFormats, selection: $model.selectedFormatId) {
                        TableColumn("Option") { format in
                            Text(format.optionLabel)
                        }
                        TableColumn("Size") { format in
                            Text(format.sizeText)
                        }
                        TableColumn("Code") { format in
                            Text(format.id)
                        }
                    }
                    .frame(minHeight: 220)
                }
                .padding(8)
            }

            GroupBox("Output") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Output folder", text: $model.outputFolderPath)
                            .textFieldStyle(.roundedBorder)
                        Button("Browse...") {
                            model.browseForFolder()
                        }
                        .disabled(model.isDownloading)
                    }

                    HStack {
                        TextField(
                            "File name (no extension)",
                            text: Binding(
                                get: { model.fileName },
                                set: { newValue in
                                    model.fileName = newValue
                                    model.fileNameEdited = true
                                }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        Spacer()
                    }

                    Text(model.resolvedOutputLabel)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .padding(8)
            }

            GroupBox("Download") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Download") {
                            model.startDownload()
                        }
                        .disabled(!model.canDownload)

                        if model.isDownloading {
                            ProgressView()
                                .progressViewStyle(.circular)
                        }

                        Spacer()
                        Text(model.status)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }

                    ScrollView {
                        Text(model.logText)
                            .font(.system(.body, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(.vertical, 4)
                    }
                    .frame(minHeight: 140)
                }
                .padding(8)
            }
        }
        .padding(16)
        .frame(minWidth: 860, minHeight: 680)
        .onAppear {
            model.markViewAppeared()
        }
        .alert("Error", isPresented: $model.showingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alertMessage)
        }
    }
}

@MainActor
final class AppModel: ObservableObject, @unchecked Sendable {
    @Published var urlInput: String = ""
    @Published var urlQueue: [String] = []
    @Published var currentQueueIndex: Int = 0
    @Published var formats: [Format] = []
    @Published var filter: FormatFilter = .all
    @Published var selectedFormatId: Format.ID? = nil
    @Published var outputFolderPath: String
    @Published var fileName: String = ""
    @Published var fileNameEdited: Bool = false
    @Published var status: String = "Ready"
    @Published var logText: String = ""
    @Published var isFetching: Bool = false
    @Published var isDownloading: Bool = false
    @Published var alertMessage: String = ""
    @Published var showingAlert: Bool = false

    private let service = YtDlpService()
    private var currentTitle: String = ""
    private var downloadProcess: Process?
    private static let logFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    @AppStorage("ytDlpPath") private var ytDlpPath: String = "yt-dlp"
    @AppStorage("lastOutputFolder") private var lastOutputFolder: String = ""

    init() {
        self.outputFolderPath = ""
        log("AppModel initialized.")
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let defaultPath = downloads?.path ?? ""
        let saved = lastOutputFolder.isEmpty ? defaultPath : lastOutputFolder
        self.outputFolderPath = saved
        log("Default output folder: \(self.outputFolderPath)")
    }

    var canFetchFormats: Bool {
        if !currentQueueURL.isEmpty {
            return !isFetching && !isDownloading
        }
        return !isFetching && !isDownloading && !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canAdvanceToNextVideo: Bool {
        currentQueueIndex + 1 < urlQueue.count && !isFetching && !isDownloading
    }

    var queueStatusText: String {
        guard !urlQueue.isEmpty else { return "Queue empty" }
        return "Video \(currentQueueIndex + 1) of \(urlQueue.count)"
    }

    private var currentQueueURL: String {
        guard currentQueueIndex < urlQueue.count else { return "" }
        return urlQueue[currentQueueIndex]
    }

    var filteredFormats: [Format] {
        switch filter {
        case .all:
            return formats
        case .videoAudio:
            return formats.filter { $0.type == "Video+Audio" }
        case .videoOnly:
            return formats.filter { $0.type == "Video-Only" }
        case .audioOnly:
            return formats.filter { $0.type == "Audio-Only" }
        }
    }

    var selectedFormat: Format? {
        guard let selectedFormatId else { return nil }
        return formats.first { $0.id == selectedFormatId }
    }

    var resolvedOutputLabel: String {
        let folder = outputFolderPath.isEmpty ? "(not set)" : outputFolderPath
        let name = resolvedFileName()
        let ext = selectedFormat?.ext ?? "ext"
        return "Will save as: \(folder)/\(name).\(ext)"
    }

    var canDownload: Bool {
        !isDownloading && selectedFormatId != nil && !currentQueueURL.isEmpty
    }

    func fetchFormats() {
        if currentQueueURL.isEmpty {
            addUrlToQueue()
        }
        let trimmed = currentQueueURL.trimmingCharacters(in: .whitespacesAndNewlines)
        logText = ""
        log("Fetch formats tapped.")
        log("URL: \(trimmed.isEmpty ? "(empty)" : trimmed)")
        let ytDlpPath = self.ytDlpPath
        log("yt-dlp path: \(ytDlpPath)")
        guard isValidYouTubeURL(trimmed) else {
            log("Validation failed: invalid URL.")
            showAlert("Please enter a valid YouTube URL (youtube.com or youtu.be).")
            return
        }

        isFetching = true
        status = "Fetching formats..."
        selectedFormatId = nil

        Task.detached { [weak self] in
            guard let self else { return }
            do {
                await MainActor.run {
                    self.log("Running yt-dlp -J ...")
                }
                let info = try self.service.fetchVideoInfo(
                    url: trimmed,
                    ytDlpPath: ytDlpPath,
                    log: { message in
                        Task { @MainActor in
                            self.log(message)
                        }
                    }
                )
                await MainActor.run {
                    self.currentTitle = info.title
                    self.formats = info.formats
                    self.status = info.formats.isEmpty ? "No formats found." : "Formats loaded."
                    self.log("Formats loaded: \(info.formats.count)")

                    if self.fileName.isEmpty && !self.fileNameEdited {
                        self.fileName = self.sanitizeFileName(info.title)
                        self.log("Auto-filled file name from title.")
                    }
                    self.isFetching = false
                }
            } catch {
                await MainActor.run {
                    self.status = "Ready"
                    self.log("Fetch formats failed: \(error.localizedDescription)")
                    self.showAlert(error.localizedDescription)
                    self.isFetching = false
                }
            }
        }
    }

    func browseForFolder() {
        log("Browse for folder opened.")
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"

        if panel.runModal() == .OK {
            if let url = panel.url {
                outputFolderPath = url.path
                lastOutputFolder = url.path
                log("Output folder selected: \(url.path)")
            }
        } else {
            log("Browse for folder cancelled.")
        }
    }

    func startDownload() {
        guard let selectedFormatId else {
            log("Download blocked: no format selected.")
            showAlert("Please select a format to download.")
            return
        }

        let trimmed = currentQueueURL.trimmingCharacters(in: .whitespacesAndNewlines)
        log("Download tapped.")
        log("URL: \(trimmed.isEmpty ? "(empty)" : trimmed)")
        guard isValidYouTubeURL(trimmed) else {
            log("Validation failed: invalid URL.")
            showAlert("Please enter a valid YouTube URL (youtube.com or youtu.be).")
            return
        }

        guard validateOutputFolder(path: outputFolderPath) else {
            log("Output folder invalid or not writable: \(outputFolderPath)")
            showAlert("Output folder is invalid or not writable.")
            return
        }

        let outputTemplate = outputTemplatePath()
        log("Format ID: \(selectedFormatId)")
        log("Output template: \(outputTemplate)")
        log("yt-dlp path: \(ytDlpPath)")
        isDownloading = true
        status = "Downloading..."
        logText = ""

        do {
            downloadProcess = try service.startDownload(
                url: trimmed,
                formatId: selectedFormatId,
                outputTemplate: outputTemplate,
                ytDlpPath: ytDlpPath,
                onOutput: { [weak self] text in
                    Task { @MainActor in
                        self?.appendRawOutput(text)
                    }
                },
                onTermination: { [weak self] code in
                    Task { @MainActor in
                        self?.isDownloading = false
                        if code == 0 {
                            let finalPath = self?.resolvedOutputLabel.replacingOccurrences(of: "Will save as: ", with: "") ?? ""
                            self?.status = "Download complete: \(finalPath)"
                            self?.log("Download completed successfully.")
                        } else {
                            self?.status = "Download failed."
                            self?.log("Download failed with exit code \(code).")
                            self?.showAlert("Download failed. Please check yt-dlp output and try again.")
                        }
                    }
                },
                log: { [weak self] message in
                    Task { @MainActor in
                        self?.log(message)
                    }
                }
            )
            log("yt-dlp process started.")
        } catch {
            isDownloading = false
            log("Download failed to start: \(error.localizedDescription)")
            showAlert(error.localizedDescription)
        }
    }

    private func outputTemplatePath() -> String {
        let folder = outputFolderPath
        let name = resolvedFileName()
        return "\(folder)/\(name).%(ext)s"
    }

    private func resolvedFileName() -> String {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return sanitizeFileName(currentTitle.isEmpty ? "video" : currentTitle)
        }
        return sanitizeFileName(trimmed)
    }

    private func validateOutputFolder(path: String) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        guard exists && isDir.boolValue else { return false }
        return FileManager.default.isWritableFile(atPath: path)
    }

    private func sanitizeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: " ")
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isValidYouTubeURL(_ text: String) -> Bool {
        guard let url = URL(string: text) else { return false }
        guard let host = url.host?.lowercased() else { return false }
        return host.contains("youtube.com") || host.contains("youtu.be")
    }

    private func showAlert(_ message: String) {
        alertMessage = message
        showingAlert = true
    }

    func addUrlToQueue() {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        urlQueue.append(trimmed)
        log("Added URL to queue: \(trimmed)")
        urlInput = ""
        if urlQueue.count == 1 {
            currentQueueIndex = 0
        }
    }

    func advanceToNextVideo() {
        guard currentQueueIndex + 1 < urlQueue.count else { return }
        currentQueueIndex += 1
        formats = []
        selectedFormatId = nil
        currentTitle = ""
        fileNameEdited = false
        fileName = ""
        status = "Ready"
        log("Moved to next video: \(currentQueueURL)")
    }

    func markViewAppeared() {
        log("Main window appeared.")
    }

    private func log(_ message: String) {
        let timestamp = Self.logFormatter.string(from: Date())
        logText.append("[\(timestamp)] \(message)\n")
    }

    private func appendRawOutput(_ text: String) {
        if text.hasSuffix("\n") {
            logText.append(text)
        } else {
            logText.append(text + "\n")
        }
    }
}
