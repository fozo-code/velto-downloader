#!/usr/bin/env python3
"""Patch the scaffolded Flutter project: release signing and window title."""
import re
import sys
import pathlib

root = pathlib.Path(sys.argv[1])
gradle = root / "android" / "app" / "build.gradle.kts"
s = gradle.read_text()

block = '''    signingConfigs {
        create("release") {
            storeFile = file("key.jks")
            storePassword = "velto2026"
            keyAlias = "velto"
            keyPassword = "velto2026"
        }
    }

'''

if 'storeFile = file("key.jks")' not in s:
    s, n = re.subn(r'(?m)^android\s*\{', 'android {\n' + block, s, count=1)
    if n != 1:
        raise SystemExit("could not find the android block")

s = s.replace('signingConfig = signingConfigs.getByName("debug")',
              'signingConfig = signingConfigs.getByName("release")')

# make sure the release build type actually uses it
m = re.search(r'(?m)^(\s*)release\s*\{\s*$', s)
if m and 'signingConfig = signingConfigs.getByName("release")' not in s:
    indent = m.group(1) + "    "
    s = s[:m.end()] + "\n" + indent + 'signingConfig = signingConfigs.getByName("release")' + s[m.end():]

gradle.write_text(s)
print("--- android/app/build.gradle.kts ---")
print(s)

main_cpp = root / "windows" / "runner" / "main.cpp"
if main_cpp.exists():
    t = main_cpp.read_text()
    t = t.replace('L"downloader"', 'L"Velto Downloader"')
    t = t.replace('L"velto_downloader"', 'L"Velto Downloader"')
    main_cpp.write_text(t)
    print("window title patched")
