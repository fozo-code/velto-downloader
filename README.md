# Velto Downloader

Downloader for YouTube, TikTok, Instagram, Facebook, Reddit and Threads. Video (MP4) or audio (MP3), no watermark.
Written in Flutter, one codebase for Android and Windows.

- `app/` - the Flutter app (`lib/`, `assets/fonts/`, and the Android platform files the build overlays)
- The workflows scaffold the platform folders with `flutter create`, copy the app in, then build.
- Android is a thin client for the API at https://dl.velto.cyou; Windows runs yt-dlp and ffmpeg locally.

Both apps check this repository's latest release on launch and offer an in-app update (حدث الآن / لاحقًا).
