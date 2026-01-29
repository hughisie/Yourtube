import Foundation

struct Format: Identifiable, Hashable {
    let id: String
    let ext: String
    let resolution: String
    let fps: String
    let type: String
    let sizeText: String

    var optionLabel: String {
        let res = resolution.isEmpty ? "Unknown quality" : resolution
        let fpsText = fps.isEmpty ? "" : " \(fps) fps"
        let kind = type.isEmpty ? "Video" : type
        let fileType = ext.isEmpty ? "" : " (\(ext))"
        if kind == "Audio-Only" {
            return "Audio\(fileType)"
        }
        return "\(res)\(fpsText) \(kind)\(fileType)"
    }
}

struct VideoInfo {
    let title: String
    let formats: [Format]
}

enum FormatFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case videoAudio = "Video + Audio"
    case videoOnly = "Video Only"
    case audioOnly = "Audio Only"

    var id: String { rawValue }
}

struct YtDlpJSON: Decodable {
    let title: String?
    let formats: [YtDlpFormat]?
}

struct YtDlpFormat: Decodable {
    let format_id: String?
    let ext: String?
    let width: Int?
    let height: Int?
    let fps: Double?
    let vcodec: String?
    let acodec: String?
    let filesize: Int64?
    let filesize_approx: Int64?
    let tbr: Double?
    let abr: Double?
    let vbr: Double?
    let format_note: String?
}
