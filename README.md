# YouTubeDownloader (macOS)

SwiftUI desktop app that wraps `yt-dlp` for fetching formats and downloading YouTube videos.

## Requirements
- macOS 13+
- Xcode 15+ (or newer) for building
- `yt-dlp` installed (the app uses it to fetch formats and download)

## Install yt-dlp
Recommended via Homebrew:
```sh
brew install yt-dlp
```

If you install it somewhere else, open the app and set **Settings → yt-dlp path** to the full path.

## Run from source (Xcode)
1. Open `YouTubeDownloader` in Xcode (File → Open).
2. Select the `YouTubeDownloader` scheme.
3. Run.

## Run from source (SwiftPM)
```sh
cd "YouTubeDownloader"
swift run
```

## Build a standalone app bundle
```sh
cd "YouTubeDownloader"
swift build -c release

mkdir -p "Build/YouTubeDownloader.app/Contents/MacOS" "Build/YouTubeDownloader.app/Contents/Resources"
cp ".build/release/YouTubeDownloader" "Build/YouTubeDownloader.app/Contents/MacOS/YouTubeDownloader"
chmod +x "Build/YouTubeDownloader.app/Contents/MacOS/YouTubeDownloader"
cp "Assets/AppIcon.icns" "Build/YouTubeDownloader.app/Contents/Resources/AppIcon.icns"
cat <<'EOF' > "Build/YouTubeDownloader.app/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>YouTubeDownloader</string>
    <key>CFBundleIdentifier</key>
    <string>com.m4owen.YouTubeDownloader</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>YouTubeDownloader</string>
    <key>CFBundleDisplayName</key>
    <string>YouTubeDownloader</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Install to /Applications (optional)
sudo ditto "Build/YouTubeDownloader.app" "/Applications/YouTubeDownloader.app"
```

## Usage
1. Paste a YouTube URL and click **Fetch Formats**.
2. Choose a format, set output folder / filename.
3. Click **Download**.

## Notes
- Default output folder is `~/Downloads`.
- Filename defaults to the video title if left blank.
