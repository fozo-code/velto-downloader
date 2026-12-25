#!/usr/bin/env python3
"""Patch the scaffolded Flutter project: signing, app id, window title."""
import sys, pathlib

root = pathlib.Path(sys.argv[1])

gradle = root / "android" / "app" / "build.gradle.kts"
s = gradle.read_text()
if "signingConfigs" not in s:
    s = s.replace(
        "    buildTypes {",
        """    signingConfigs {
        create("release") {
            storeFile = file("key.jks")
            storePassword = "velto2026"
            keyAlias = "velto"
            keyPassword = "velto2026"
        }
    }

    buildTypes {""",
        1,
    )
s = s.replace('signingConfig = signingConfigs.getByName("debug")',
              'signingConfig = signingConfigs.getByName("release")')
gradle.write_text(s)

main_cpp = root / "windows" / "runner" / "main.cpp"
if main_cpp.exists():
    t = main_cpp.read_text()
    t = t.replace('L"downloader"', 'L"Velto Downloader"')
    t = t.replace('L"velto_downloader"', 'L"Velto Downloader"')
    main_cpp.write_text(t)

print("patched", root)
