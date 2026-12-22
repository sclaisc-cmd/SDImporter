# SDImporter

<p align="center">
  <img width="400" alt="SDImporter Screenshot" src="https://github.com/user-attachments/assets/19faca2d-798f-4b7c-b82c-d41975595279" />
</p>


A lightweight native **macOS menu bar app** (Swift + SwiftUI) for importing photos and videos from camera SD cards with RAW+JPG alignment, customizable naming templates, optional Adobe DNG conversion, date selection, duplicate skipping, and safe cleanup.

繁體中文簡介：輕量原生 **macOS Menu Bar 工具**，插入相機 SD 卡後自動偵測、對齊 RAW+JPG 檔名、自訂日期／連拍序號格式、支援 Adobe DNG Converter、按日期勾選匯入、去重及安全刪除原檔。

---

## Features / 主要功能

- **Auto SD Card Detection** — Monitors removable camera volumes (`DCIM`, `PRIVATE/M4ROOT`, `AVCHD`, `MP_ROOT`) and opens the import window automatically when inserted.
- **Customizable Naming Templates** — Defaults to `YYYY-MM-DD/YYYY-MM-DD-hh-mm-ss-0001.jpg`. Supports `{YYYY}`, `{MM}`, `{DD}`, `{HH}`, `{mm}`, `{ss}`, `{SEQ}`, `{ORIG}`, and `{CAMERA}` tokens with live preview.
- **Per-Second Burst Numbering** — Sequence resets to `0001` each second and increments only for burst shots within the same second; automatically avoids filename collisions.
- **RAW + JPG Pair Alignment** — Pairs matching RAW and JPG/HEIC files in the same folder using EXIF `DateTimeOriginal` (preferring the RAW file's timestamp) so both share the exact same filename and sequence number.
- **Optional Adobe DNG Conversion** — Converts camera RAW files to `.dng` using your local **Adobe DNG Converter** (lossless `-c` or uncompressed `-u`), with a choice to keep **`.dng` only** or retain originals in **`./original/`**.
- **By-Date Breakdown & Checkboxes** — Shows per-day shot/video/file counts with individual checkboxes and an **Import All** toggle.
- **Subfolder Organization** — Optional separation into `RAW/`, `JPG/`, and `VIDEO/` subfolders under each date directory.
- **Duplicate Detection** — Fast head+tail SHA-256 fingerprinting (`~/Library/Application Support/SDImporter/import-history.json`) skips already-imported files.
- **Safe SD Card Cleanup & Auto-Eject** — Optional **Delete SD card copy after import** with a mandatory warning confirmation dialog; files are deleted *only* after copy/DNG conversion passes verification. Never deletes skipped duplicates or failed/cancelled files. Optional auto-eject on clean completion.
- **Bilingual & Themes** — Live toggle between **繁體中文 / English** and **System / Light / Dark** appearance.

---

## Requirements / 系統需求

- **macOS 13.0+** (Apple Silicon `arm64`)
- **Xcode Command Line Tools** (`xcode-select --install`) — full Xcode is **not** required
- *(Optional)* [Adobe DNG Converter](https://helpx.adobe.com/camera-raw/using/adobe-dng-converter.html) installed at `/Applications/Adobe DNG Converter.app` (only needed for RAW → DNG conversion)

---

## Build & Run / 編譯與執行

```bash
git clone https://github.com/<your-username>/SDImporter.git
cd SDImporter

# Build build/SDImporter.app (no full Xcode required)
./scripts/build_app.sh

# Run core logic tests
./scripts/run_tests.sh

# Launch the menu bar app
open build/SDImporter.app
```

You can drag `build/SDImporter.app` into `/Applications` if you want to keep it permanently.

---

## Project Structure / 專案結構

```text
SDImporter/
├── Package.swift
├── scripts/
│   ├── build_app.sh          # Compiles & packages build/SDImporter.app via swiftc
│   └── run_tests.sh          # Runs standalone core logic test suite
├── Sources/
│   ├── SDImporterCore/       # Pure logic: scanning, EXIF, naming, dedup, DNG, import
│   └── SDImporterApp/        # SwiftUI MenuBarExtra app, volume monitor, views, i18n
└── Tests/
    └── SDImporterCoreTests/  # XCTest unit tests (for full Xcode environments)
```

---

## License

[MIT](LICENSE)
