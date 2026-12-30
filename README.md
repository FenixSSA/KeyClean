# KeyClean

**Clean your Mac keyboard without accidental keystrokes.**

KeyClean is a lightweight, native macOS menu bar utility that temporarily blocks keyboard input while you clean your keyboard. It requires an explicit start, leaves the mouse and trackpad available, and restores keyboard input automatically after two minutes.

- Swift and AppKit, with no external package dependencies.
- macOS 13 or later; no main window or Dock icon.
- Two-minute keyboard lock with a visible menu bar indicator and manual unlock.
- Local operation only: no accounts, telemetry, or cloud services.

The current app interface is in Russian. This README documents the corresponding menu labels in both languages.

## Quick start

1. Build KeyClean from source using the instructions below and place the resulting `KeyClean.app` in `/Applications` if you want to use it regularly.
2. Open the app and click the keyboard icon in the menu bar. Select **Check permissions…** (`Проверить доступ…`) and follow the macOS permission guide. The guide may ask you to reopen KeyClean after granting a permission.
3. Select **Lock keyboard** (`Заблокировать клавиатуру`). Wait for the padlock icon to appear before cleaning.
4. To restore typing at any time, click the icon with your mouse or trackpad and select **Unlock keyboard** (`Разблокировать клавиатуру`). Quitting KeyClean also unlocks the keyboard.

The lock expires after 120 seconds. Stop cleaning as soon as the padlock disappears. Each new lock requires an explicit menu command. In a full-screen app, move the pointer to the top of the display to reveal the menu bar.

## Permissions and privacy

KeyClean uses a Core Graphics event tap in the current interactive user session. macOS requires permission for active input filtering; the setup guide detects the relevant permissions independently.

| Permission | Purpose |
| --- | --- |
| Input Monitoring | macOS may require this while granting access to the input-control capability. |
| Accessibility / Device Control and Data Access | Allows the active event tap to suppress keyboard input. |

On macOS 27.0–27.2, the control permission may appear as **Device Control and Data Access** (`Управление устройством и доступ к данным`); on macOS 27.3 or later, the guide uses **System & App Protection Override**. On earlier systems, it is labeled Accessibility (`Универсальный доступ`). Follow the system settings links in the KeyClean permission guide. If macOS retains permission for an older signed copy, remove that stale entry and add the actual running app again. The guide can reveal the app in Finder.

The event tap exists **only while the keyboard is locked**. KeyClean checks event types, not typed text, and retains no keystrokes. It sends no data over the network, creates no synthetic keyboard events, and does not change the system keyboard layout or remap any key.

## Safety and limitations

KeyClean is a convenience tool for cleaning, not a security or parental-control solution.

- Power, Touch ID, the macOS login screen and protected input remain controlled by the operating system. Hardware and firmware may handle some keys before macOS delivers their events to an app.
- Keyboard locking ends if macOS reports a sleep/wake, display power, session change, secure input, or event-tap failure. Check the menu bar icon after any such event.
- Supported auxiliary keys (brightness, volume, playback and backlight) are filtered when the corresponding events reach the tap. System-handled actions may still occur.
- KeyClean preserves the initial Caps Lock state through IOKit. A brief LED flash was observed on a built-in MacBook keyboard before the original state was restored. Complete suppression of that hardware flash is not guaranteed.

## Build from source

### Requirements

- macOS 13 or later.
- Xcode with an appropriate macOS SDK; test target requires macOS 14 or later.
- No Swift Package Manager, Homebrew or other third-party dependencies.

Clone the repository and open the Xcode project:

```sh
git clone https://github.com/FenixSSA/KeyClean.git
cd KeyClean
open KeyClean.xcodeproj
```

Choose the **KeyClean** scheme and **My Mac** destination. Use **Run** (⌘R) to launch, or build from the command line:

```sh
xcodebuild -project KeyClean.xcodeproj \
  -scheme KeyClean \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  build
```

The resulting app is in `build/DerivedData/Build/Products/Release/KeyClean.app`. The default local build uses ad hoc signing. For a stable identity across rebuilds, create the ignored `Config/Signing.local.xcconfig` file with your own signing identity and developer team, for example:

```xcconfig
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

macOS may require permissions to be granted again if the signing identity or bundle identifier changes. Quit an installed copy of KeyClean through its menu before launching another build from Xcode.

### Tests

```sh
xcodebuild -project KeyClean.xcodeproj \
  -scheme KeyClean \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  test
```

The unit tests use a simulated event tap rather than locking the physical keyboard. For a manual check, open an empty TextEdit document, confirm typing works before locking, then verify typing is suppressed while mouse selection remains available. Test both manual unlock and automatic unlock after 120 seconds.

## Architecture

- `KeyboardLock.swift` owns the lock state and unlock timer on the main run loop.
- `SessionTap.swift` creates the temporary Core Graphics session event tap.
- `CapsLock.swift` restores the initial Caps Lock state when supported by macOS.
- `AccessGuide.swift` and `StatusMenu.swift` provide the setup guide and menu controls.

The event mask includes key down, key up, modifier changes, and known auxiliary keyboard events. Additional mouse buttons, power events, unknown system event subtypes, and system notifications are not blocked.

## Contributing

Issues and pull requests are welcome. For permission or keyboard-filtering issues, include the macOS version, Mac model and a reproducible sequence of actions; do not include typed text or private system logs. Keep changes focused and use the simulated event-tap tests before testing on a physical keyboard.

## License

Copyright © 2026 FenixSSA and contributors.

KeyClean is released under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for copyright and attribution information.

This project is independent and is not affiliated with Apple.
