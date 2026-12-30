# Hush Native Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A personal, re-signed copy of the WhatsApp Mac app with Hush's four features, swapped in for the original once proven.

**Architecture:** `native/build.sh` copies the installed app, adds `Hush.dylib` as a load command and re-signs the copy. The library is Swift (rules, storage, screens) plus one C file for function replacement. `HushCore` stays shared and tested with `swift test`.

**Tech Stack:** Swift, UIKit (Mac Catalyst), CryptoKit, LocalAuthentication, Objective-C runtime.

**Spec:** `docs/superpowers/specs/2026-12-30-hush-native-design.md`

## Global Constraints

- Accept only WhatsApp `26.49.75`. Never write to `/Applications/WhatsApp.app` before Task 6.
- Bundle id `local.hush.native`, name "Hush", our own icon. No WhatsApp app groups in the entitlements.
- No third-party dependencies. Never log message text, names, numbers or key data.
- Build output only in git-ignored `build/`. Never commit or share the copy.
- Settings `ticks`, `typing`, `deleted`, `lock`: all on by default. Away limit 300 seconds.
- Linking and the swap each need the owner's clear yes.

## Review Focus

1. The key file is damaged or the master key is refused: stop with a message; never overwrite it with an empty one (Task 1).
2. WhatsApp updates before a rebuild: the build stops and the last good copy stays (Task 1).
3. Two copies of Hush open at once: the second quits, so they cannot overwrite each other's keys (Task 1).
4. A blocked read receipt is queued and sent after a restart (Tasks 3 and 5).
5. The swap is interrupted halfway: the original is still in the backup and undo works (Task 6).

---

### Task 1: The copy, with encrypted login storage

**Files:** Create `Sources/HushCore/KeyStore.swift`, `Tests/HushCoreTests/KeyStoreTests.swift`, `native/build.sh`, `native/add_library.py`, `native/interpose.c`, `native/Hush.swift`.

**Produces:** `final class KeyStore { init(file: URL, key: SymmetricKey) throws; func add/copy/update/delete }`, same results as the system keychain calls. `add_library.py <arm64 binary> <load path>`.

- [x] Write failing tests: add then read; duplicate refused; missing item; update; delete; match-all; survives reopening; file contains no plain text; wrong key or damaged file throws and leaves the file unchanged; unsupported value refused.
- [x] Implement with AES-GCM and atomic writes readable only by the owner. Run `swift test`. Expected: PASS.
- [x] Build the copy into a temporary name, verify its signature, then replace the last good build.
- [x] Check: `native/build.sh` with a wrong expected version stops and keeps the old build.
- [x] Check signed out: login code appears; after a restart the saved keys still read back; none of the installed app's data is open.

### Task 2: Lock, cover and launch check

**Files:** Create `native/CoverController.swift`, `native/Hooks.swift`. Modify `native/Hush.swift`. Reuse `LockPolicy`, `CoverPolicy`.

**Produces:** `struct Hook { feature, className, selector, encoding }`; `func check(_ hook: Hook) -> Bool`.

- [x] Test: right name and shape is `working`; missing class, missing method or different shape is `broken`.
- [x] Put the cover in its own window above every app window. Check: the lock hides the login screen; misnaming one hook shows the warning.

### Task 3: Checkpoint

- [x] Ask the owner before linking: main or spare number, and helper ready.
- [x] Count calls to each attachment point with the helper; record counts only. Check the receipt queue after a restart.
  - 2026-12-30, one-to-one chat: ticks, typing (1), recording (2, repeated every 0.1 s), stopped (0) and delete for everyone (chat open and closed) each reached their function. Other tick paths carried nothing.
  - Groups not tested, by the owner's choice. A withheld tick being sent after a restart can only be tested once ticks are blocked (Task 5).
- [ ] Stop and report. Do not start Task 4 if one is wrong without the owner's decision.

### Task 4: Features and settings

- [x] Block receipts except during "Mark as read"; block typing and recording; keep others' deletions and label them. Settings apply at once.
- [x] Test each rule in `HushCore` first, then connect it.

### Task 5: Helper test

- [ ] Run the table in the web plan's Task 5, plus: ticks stay grey after restarting Hush; the "Deleted" label shows on text and photos, and redraws in an open chat; "played" stays hidden; status views.
  - 2026-12-30, one-to-one, confirmed by the owner and the log: ticks, typing and recording hidden; deleted text and photos kept; ticks still grey after a restart; "Mark as Read" works. It skipped a played voice note; fixed, not rechecked live.
  - Not tested: groups, status views, two chat windows.
- [x] Independent review of the whole branch; fix what matters with a failing test first.

### Task 6: Swap

Dropped 2026-12-30: the owner opens Hush as a separate app instead.

**Files:** Create `native/swap.sh` (`install`, `undo`).

- [ ] Test on stand-in folders: install, undo, interrupted install, and refusing to overwrite an existing backup.
- [ ] Refuse a build made with `HUSH_COUNT` or `HUSH_DEBUG`.
- [ ] Ask the owner, then run it. Expected: Hush opens from Applications, and the backup's signature verifies.
