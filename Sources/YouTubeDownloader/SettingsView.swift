import SwiftUI

struct SettingsView: View {
    @AppStorage("ytDlpPath") private var ytDlpPath: String = "yt-dlp"

    var body: some View {
        Form {
            TextField("yt-dlp path", text: $ytDlpPath)
                .textFieldStyle(.roundedBorder)
            Text("Leave as 'yt-dlp' to use PATH. Enter a full path to override.")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(20)
        .frame(width: 420)
    }
}
