# 1564 Studio

**1564 Studio** is a 100% local-only, native macOS screenwriting and dramatic writing studio built with **Swift** and **AppKit** for Apple Silicon.

## Key Features

- **100% Offline & Local-Only:** Zero accounts, zero telemetry, zero cloud lock-in, and zero background network activity. Your manuscripts stay strictly on your Mac in an open UTF-8 JSON `.1564` document format.
- **Physical A4 Screenplay Engine:** True physical A4 geometry (`595.28 × 841.89 pt`), incremental pagination, scene numbering, continuation rules, and independent Desk (Day/Night) and Paper (White/Dark) themes.
- **Albanian & Multilingual First-Class Support:** Full bilingual UI (English / Shqip), NFC Unicode normalization, and `en_US_POSIX` locale-stable casing for Albanian `ë` / `ç` diacritics.
- **Professional Interchange:** Lossless FDX (Final Draft) and Fountain import/export, legacy text script import, and print-ready physical A4 PDF export (screenplay & multi-column AV documentary tables).
- **Data Safety:** Atomic file writes, crash-recovery journals, and configurable local 3-minute rolling backups.

## Requirements

- macOS 13.0+ (Apple Silicon recommended)
- Xcode / Swift 5.10+ toolchain

## Build & Test

Run the full test suite from the repository root:

```bash
swift test
```

Run the app directly via SwiftPM:

```bash
swift run StudioApp
```

## Packaging

Build a signed local `1564 Studio.app` bundle:

```bash
./Packaging/package.sh
```

To build the bundle without copying it into `/Applications`:

```bash
STUDIO_SKIP_INSTALL=1 ./Packaging/package.sh
```

To generate a distributable compressed `.dmg` image and SHA-256 checksum:

```bash
./Packaging/make_dmg.sh
```

## License

MIT License — see [LICENSE](LICENSE).

---

Created by Florent Kurtalani
