# EduPy

<p align="center">
  <img src="assets/logo/edupy_logo.png" width="180" alt="EduPy — Jupyter-style Python notebooks running on Android">
</p>

<p align="center">
  <a href="https://github.com/ameen68-ali/edupy/releases/latest"><img alt="Download APK" src="https://img.shields.io/github/v/release/ameen68-ali/edupy?style=for-the-badge&label=Download%20APK&color=2ea043"></a>
  <img alt="Platform" src="https://img.shields.io/badge/Android-7.0%2B%20arm64--v8a-brightgreen?style=for-the-badge">
  <img alt="Python" src="https://img.shields.io/badge/Python-3.10-3776AB?style=for-the-badge&logo=python&logoColor=white">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.8%2B-02569B?style=for-the-badge&logo=flutter&logoColor=white">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge"></a>
</p>

**Jupyter-style notebooks that run Python entirely on your phone.**

Code and Markdown cells, per-project `data/` and `outputs/` folders, real Matplotlib figures, and a scientific stack that ships with the app (NumPy, Pandas, Matplotlib, SciPy, scikit-learn). No server, no remote kernel, no internet connection needed once installed.

### Why this exists

Most ways to run Python on Android either stream your code to a remote machine (so you need a connection, an account, and you send your data somewhere) or stop at a REPL with no cells, no plots, and no files. EduPy embeds CPython in-process with [Chaquopy](https://chaquo.com/chaquopy/) and keeps the notebook model: the kernel runs on the device, state persists between cells, and your work survives a flight, a classroom with no Wi-Fi, or an air-gapped lab.

### Try it in 30 seconds

1. Download the [latest APK](https://github.com/ameen68-ali/edupy/releases/latest) and install it (you may need to allow installs from your browser or file manager).
2. Open EduPy and create a project from a template.
3. Run the first cell:

```python
import numpy as np, matplotlib.pyplot as plt
x = np.linspace(0, 6.28, 200)
plt.plot(x, np.sin(x)); plt.title("hello from your phone")
```

> ⚠️ **arm64 only.** The bundled Python and wheel set target `arm64-v8a`, which covers virtually every phone from 2018 onward. x86_64 emulators require a custom build - see [Building for release](#building-for-release).

---

## Table of contents

- [Try it in 30 seconds](#try-it-in-30-seconds)
- [Overview](#overview)

- [Features](#features)
- [Technology](#technology)
- [Prerequisites](#prerequisites)
- [Getting started](#getting-started)
- [Building for release](#building-for-release)
- [Architecture](#architecture)
- [Python environment](#python-environment)
- [Project layout](#project-layout-on-device)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [Limitations](#limitations)
- [Distribution and contributions](#distribution-and-contributions)
- [License](#license)

---

## Overview

EduPy targets instructors and learners who want a notebook workflow on Android: create projects, edit cells, run Python, manage files under `data/` and `outputs/`, and export or share work. Execution stays on device; connectivity is optional after install.

---

## Features

| Area | Capability |
|------|-------------|
| Notebooks | Code and Markdown cells, reorder and merge/split helpers, templates, autosave-oriented editing |
| Execution | Run cell / run all, kernel restart and interrupt, configurable cell timeouts |
| Outputs | Stdout/stderr/repr, errors, matplotlib-style figures captured to `outputs/` |
| Files | Drawer for `data/` and `outputs/`, upload, preview, rename, multi-select share |
| Portability | Project ZIP export/import, `.ipynb` import/export (see converter under `lib/services/`), HTML/PDF exports where supported in-app |
| Settings | Theme, editor options, kernel timeout, onboarding and favorites |

---

## Technology

| Layer | Details |
|------|---------|
| Client | Flutter (Dart), SDK `^3.8.1`; entry `lib/main.dart` |
| Android | Kotlin `MainActivity`, method channel `edupy/kernel` |
| Python | Chaquopy 15.x, Python 3.10; kernel script `android/app/src/main/python/kernel.py` |
| Native bridge | `android/app/src/main/kotlin/com/example/edupy/KernelManager.kt`: session lifecycle, execution, timeouts, payload handling |

---

## Prerequisites

| Requirement | Notes |
|-------------|--------|
| Flutter | Stable channel, compatible with Dart 3.8+ |
| Android SDK | Device or emulator matching your ABI targets (see [Building for release](#building-for-release)) |
| JDK | 17 recommended for current Android Gradle Plugin tooling |
| Build-time network | Gradle dependencies and Chaquopy `pip` wheels |
| Desktop Python | Python 3.10 as Chaquopy `buildPython` during Android builds (`CHAQUOPY_BUILD_PYTHON` or default path in `android/app/build.gradle.kts`) |

---

## Getting started

```bash
git clone https://github.com/ameen68-ali/edupy.git
cd edupy
flutter pub get
flutter analyze lib    # optional
flutter test           # optional
```

Run on a connected device:

```bash
flutter devices
flutter run -d <device-id>
```

For day-to-day development on a typical x86_64 Android emulator, you may need to relax `ndk.abiFilters` in `android/app/build.gradle.kts`. Chaquopy requires `abiFilters`; this repository’s release-oriented configuration pins `arm64-v8a` only (see Building for release).

---

## Building for release

Native libraries are restricted to `arm64-v8a` in `defaultConfig.ndk.abiFilters` (Chaquopy requirement). That matches most physical phones; it does not match typical x86_64 emulators.

Release APK (ARM64):

```bash
flutter build apk --release --target-platform android-arm64
```

Android App Bundle (recommended for Play Console; ABI splits are expressed in bundle metadata used at install time):

```bash
flutter build appbundle --release --target-platform android-arm64
```

Gradle `splits { abi { … } }` cannot be combined with the Chaquopy-required `ndk.abiFilters`; Android Gradle Plugin reports a conflict. Prefer an `.aab` and Play Console or bundletool for install-time ABI selection rather than enabling both mechanisms.

---

## Architecture

1. Flutter (`lib/`) renders the notebook UI, persists project state through services such as `ProjectStore` and `NotebookService`, and invokes the platform channel.
2. Kotlin (`MainActivity`) receives `edupy/kernel` calls, delegates execution to `KernelManager`, and returns structured results to Dart.
3. Python runs in-process for the default path; user code is evaluated in the embedded environment under `android/app/src/main/python/`.

Kernel lifecycle (summary):

- One logical session per open project (`projectId`).
- Kernel is started when the notebook screen loads (after project resolution).
- State lasts across cell runs until restart, dispose, interrupt, or timeout recovery.
- Unsaved-edit recovery prompts are backed by lightweight preferences (`lib/services/recovery_service.dart`).

---

## Python environment

Packages are declared under `chaquopy { defaultConfig { pip { … } } }` in `android/app/build.gradle.kts`, with wheel-only installs (`--only-binary :all:`) and pinned versions for reproducibility.

Typical bundled scientific stack includes (exact pins in Gradle):

NumPy · Pandas · Matplotlib · Seaborn · SciPy · scikit-learn · OpenCV (headless)

To add or upgrade a dependency:

1. Choose a Chaquopy-compatible wheel and pin an exact version.
2. Re-sync Gradle and rebuild; first resolution can take noticeable time.

---

## Project layout (on device)

Application storage (conceptual paths under app-specific storage):

| Path | Purpose |
|------|---------|
| `notebooks/<projectId>/notebook.json` | Notebook document |
| `notebooks/<projectId>/data/` | User-imported datasets and assets |
| `notebooks/<projectId>/outputs/` | Generated plots and exports |
| `notebooks/<projectId>/.cache/` | Cache scratch space |

Starter templates ship from `lib/data/notebook_templates.dart` (Home → “From template”).

---

## Testing

```bash
flutter test
```

Tests cover models, converters, project store helpers, notebook templates enumeration, and related utilities (`test/`).

---

## Troubleshooting

| Symptom | Suggestion |
|---------|-------------|
| Cell hangs then errors | Allow the configured timeout; use kernel restart/interrupt from the notebook menu and retry |
| Emulator install fails after ARM64-only change | Use an arm64 system image for the AVD, or temporarily restore additional `abiFilters` for local debug only |
| Chaquopy / `pip install` fails during `:app` build | Confirm `CHAQUOPY_BUILD_PYTHON` points to Python 3.10; verify network reachability to configured indexes in `build.gradle.kts` |
| First Android build slow | Expected: Gradle, NDK artifacts, and Python wheels download and cache |

---

## Limitations

- Platform: Android is the primary deployment target in this repository.
- Stdin: interactive `input()` in cells is not supported.
- Interruption: user code in tight native loops may ignore cooperative cancellation; manual kernel restart remains the fallback.
- Cloud sync: not in current product scope; projects stay on device unless exported.

---

## Distribution and contributions

EduPy is intended to be published and used free of charge: there is no purchase required to run the app or to use this source code under the [MIT License](LICENSE). Store listings (for example Google Play) can describe the app as free to download and use, consistent with the MIT terms and any store policies.

Community help is welcome. Please open issues for bugs and ideas, and pull requests for fixes and improvements. Guidelines and expectations are in [CONTRIBUTING.md](CONTRIBUTING.md).

---

## License

EduPy is released under the [MIT License](LICENSE). You may use, modify, and redistribute the project subject to that file.

Bundled third-party components (Flutter, Chaquopy, Python wheels, Android libraries, and other native dependencies) remain under their own licenses; see each upstream project for details.
