# Contributing to EduPy

Thank you for your interest in improving EduPy. Contributions are welcome.

## Principles

- The app and this repository are maintained as free software: no fee is required to use or build from source within the terms of the [LICENSE](LICENSE).
- Keep changes focused—one coherent fix or feature per pull request is easiest to review.

## Ways to contribute

- **Issues:** report bugs, suggest features, or ask questions (include device model or emulator, Android version, and steps to reproduce when relevant).
- **Pull requests:** small diffs aligned with existing style; avoid unrelated refactors bundled with a bug fix unless agreed in the issue discussion.
- **Documentation:** corrections and clarifications in `README.md` or comments are valued.

## Before you open a PR

1. Run `flutter test`.
2. Run `dart analyze lib` (or `flutter analyze`) and address new errors introduced by your change.
3. For Android/Python behavior, describe how you validated the change (device, emulator, or build output).

## Code style

- Match surrounding Dart and Kotlin conventions (naming, formatting, import order).
- Prefer reusing existing abstractions rather than introducing parallel patterns.

Maintainer: Ameen Ali (see `README.md`).
