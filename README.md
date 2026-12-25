# Velto Downloader

Downloader for YouTube, TikTok, Instagram, Facebook, Reddit and Threads. Video (MP4) or audio (MP3), no watermark.

- `android/` - Android app (thin client for the API; the download runs on the server)
- `windows/` - Windows app (local: bundles yt-dlp and ffmpeg, nothing leaves the PC)
- `api/` - backend that runs on the VPS at https://dl.velto.cyou (deployed separately)

Both apps check this repository's latest release on launch and offer an in-app update.
