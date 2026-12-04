# 1564 Studio

**1564 Studio** is a 100% local-only, native macOS screenwriting and dramatic writing studio built with **Swift** and **AppKit** for **Apple Silicon (M-series)**.

## Download for Mac — Apple Silicon (M-series), macOS 13+

**[Download Latest Release (`1564-Studio-3.1.1-macOS-arm64.dmg`)](https://github.com/FlorentKurtalani/1564-studio/releases/latest)**

### Install in 3 Steps (English)

1. Download **`1564-Studio-3.1.1-macOS-arm64.dmg`** from [Releases](https://github.com/FlorentKurtalani/1564-studio/releases/latest) and double-click it.
2. Drag **1564 Studio** into **Applications**.
3. **First launch (one-time macOS Gatekeeper step):** Since this free open-source build is locally signed (not Apple notarized), if macOS blocks the first open, go to **System Settings → Privacy & Security → Open Anyway**. If macOS says *"1564 Studio is damaged"*, run once in Terminal:

```bash
xattr -cr "/Applications/1564 Studio.app"
```

### Instalimi në 3 Hapa (Shqip)

1. Shkarko **`1564-Studio-3.1.1-macOS-arm64.dmg`** nga [Releases](https://github.com/FlorentKurtalani/1564-studio/releases/latest) dhe klikoje dy herë.
2. Zvarrite **1564 Studio** te **Applications**.
3. **Hapja e parë (një herë e vetme për macOS Gatekeeper):** Meqë ky version falas me kod të hapur është i nënshkruar lokalisht (jo i noterizuar nga Apple), nëse macOS e bllokon hapjen e parë, shko te **System Settings → Privacy & Security → Open Anyway**. Nëse macOS shfaq *"1564 Studio is damaged"*, ekzekuto një herë në Terminal:

```bash
xattr -cr "/Applications/1564 Studio.app"
```

## System Requirements (Minimum & Recommended)

| Requirement | Minimum | Recommended |
| --- | --- | --- |
| **Chip** | Apple Silicon (M-series / `arm64`) *(Intel Macs not supported in this build)* | Apple Silicon (M-series / `arm64`) |
| **OS** | `macOS 13.0 (Ventura)` or later | Latest macOS |
| **RAM** | `8 GB` | `16 GB+` *(long 100+ page screenplays & multi-window sessions)* |
| **Storage** | `50 MB` | `200 MB+` *(local rolling backups & PDF/FDX exports)* |
| **Internet** | Not required *(100% offline & local)* | Optional only for manual update checks |

### Kërkesat e Sistemit (Shqip)

| Kërkesa | Minimale | E Rekomanduar |
| --- | --- | --- |
| **Procesori** | Apple Silicon (seria M / `arm64`) *(Mac-ët me Intel nuk mbështeten në këtë version)* | Apple Silicon (seria M / `arm64`) |
| **Sistemi Operativ** | `macOS 13.0 (Ventura)` ose më i ri | Versioni më i fundit i macOS |
| **RAM** | `8 GB` | `16 GB+` *(skenarë 100+ faqesh & dritare të shumta)* |
| **Hapësira** | `50 MB` | `200 MB+` *(kopje rezervë lokale & eksporte PDF/FDX)* |
| **Interneti** | Nuk kërkohet *(100% offline & lokal)* | Opsional vetëm për kontroll manual të përditësimeve |

## Key Features

- **100% Offline & Local-Only:** Zero accounts, zero telemetry, zero cloud lock-in, and zero background network activity. Your manuscripts stay strictly on your Mac in an open UTF-8 JSON `.1564` document format.
- **Physical A4 Screenplay Engine:** True physical A4 geometry (`595.28 × 841.89 pt`), incremental pagination, scene numbering, continuation rules, and independent Desk (Day/Night) and Paper (White/Dark) themes.
- **Albanian & Multilingual First-Class Support:** Full bilingual UI (English / Shqip), NFC Unicode normalization, and `en_US_POSIX` locale-stable casing for Albanian `ë` / `ç` diacritics.
- **Professional Interchange:** Lossless FDX (Final Draft) and Fountain import/export, legacy text script import, and print-ready physical A4 PDF export (screenplay & multi-column AV documentary tables).
- **Data Safety:** Atomic file writes, crash-recovery journals, and configurable local 3-minute rolling backups stored cleanly in `~/Library/Application Support/1564 Studio/`.

## Build from Source

Requires macOS 13.0+ (Apple Silicon M-series) and Xcode / Swift 5.10+.

```bash
# Run the full test suite
swift test

# Build and install a signed local /Applications/1564 Studio.app bundle
./Packaging/package.sh

# Generate a compressed distributable .dmg and SHA-256 checksum
./Packaging/make_dmg.sh
```

## License

MIT License — see [LICENSE](LICENSE).

---

Created by Florent Kurtalani
