# AppLocker for macOS

A native, minimal macOS app locker built entirely in Swift. No subscriptions, no accounts, no third-party code — just Touch ID standing between anyone and your private apps.

---

## What It Does

AppLocker runs silently in the background. The moment you or anyone else switches to a protected app, it instantly hides that app and asks for your fingerprint. Wrong finger or no Touch ID? The app stays hidden. Your password doesn't work either — biometrics only.

It works across desktops, Stage Manager, split view, and multi-monitor setups. It has no Dock icon and no visible window of its own. It simply exists, watches, and locks.

---

## The Story — How This Was Built From Scratch

### Step 1 — Setting Up the Environment

This was built on a Mac with no prior iOS/macOS development setup. Starting from zero:

**Install Homebrew** (if not already installed):
```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

**Install `xcodes`** — a CLI tool that makes downloading specific Xcode versions painless:
```bash
brew install xcodes
```

**Install Xcode 16.4** via xcodes. This downloads the full Xcode IDE (~4–5 GB):
```bash
xcodes install 16.4
```
Grab a coffee. It takes a while.

**Sign into Xcode with your Apple ID:**
- Open Xcode → Settings (`⌘,`) → Accounts tab
- Hit `+` → Apple ID → sign in
- You do **not** need a paid Apple Developer account to build and run on your own Mac

---

### Step 2 — Creating the Project

- File → New → Project → macOS → App
- Language: **Swift**, Interface: **SwiftUI**
- Bundle ID: `com.appLocker.AppLocker`
- **Sandbox disabled** in entitlements — required so the app can monitor and control other running applications
- `LSUIElement = true` in `Info.plist` — this is what makes the app a pure menu bar app with no Dock icon and no default window

---

### Step 3 — Making It a Menu Bar App

The `@main` entry point (`AppLockerApp.swift`) uses `@NSApplicationDelegateAdaptor` to wire in `AppDelegate` while declaring only an empty `Settings {}` scene — satisfying SwiftUI's scene requirement without creating any window:

```swift
@main
struct AppLockerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        Settings { EmptyView() }
    }
}
```

`AppDelegate` then creates the `NSStatusItem` (the menu bar icon) and registers workspace observers. The menu has two items: **Settings** and **Quit AppLocker**.

The menu bar icon shows a closed lock (`lock.fill`) with a badge count when apps are locked, and an open lock when nothing is locked.

---

### Step 4 — Monitoring App Activation

`NSWorkspace.shared.notificationCenter` delivers `didActivateApplicationNotification` every time any app comes to the foreground. AppLocker hooks into this:

```swift
nc.addObserver(self, selector: #selector(handleAppActivation(_:)),
               name: NSWorkspace.didActivateApplicationNotification, object: nil)
```

The handler receives the `NSRunningApplication` that just activated, checks its bundle ID against the locked set, and acts accordingly — all in milliseconds.

---

### Step 5 — The Core Lock Mechanic

When a locked app activates:

1. `app.hide()` is called **immediately** — suppresses any brief flash before the kill lands
2. `app.forceTerminate()` kills the process entirely (`kill -9`) — no dock dot, no Stage Manager thumbnail, nothing to peek at
3. `AuthManager` triggers a native Touch ID prompt via `LocalAuthentication`
4. On **success**: `NSWorkspace.openApplication(at: bundleURL)` cold-relaunches the app
5. On **failure/cancel**: nothing — the app is already dead, no further action needed

**Why kill instead of hide?** The original `hide()`/`unhide()` approach kept the process alive in RAM. This created two bypass paths: clicking the dock icon re-activated (and briefly flashed) the hidden process, and Stage Manager thumbnails could sometimes render live app content behind the Touch ID prompt. `forceTerminate()` closes both holes — a dead process has no windows, no dock presence, and no Stage Manager content.

**Cold start on unlock:** Because the process was destroyed, the app reloads from disk on successful auth (same as a fresh launch). For communication apps like WhatsApp the state is server-synced so nothing is lost. For any locked app, if you don't know the fingerprint you never experience the relaunch at all.

**Session tracking:** Two flags prevent re-locking after a successful auth:
- `pendingRelaunchBundleIDs` — absorbs the activation event from the cold-start launch. Stored as a `Set` so it isn't wiped by macOS briefly activating Finder while the app loads.
- `sessionUnlockedBundleID` — handles Stage Manager or split-view re-focusing the app during the same session. Cleared the moment any *other* app activates, so the lock reinstates fully the next time you leave and come back.

---

### Step 6 — Touch ID Only, No Password

The initial implementation used `.deviceOwnerAuthentication` which offers Touch ID with a fallback to the system password. Since the goal was to keep the Mac shareable (friends can use it freely) while keeping specific apps private (only your fingerprint unlocks them), the policy was changed to:

```swift
context.evaluatePolicy(
    .deviceOwnerAuthenticationWithBiometrics,
    localizedReason: "Unlock with Touch ID"
)
```

This removes the "Use Password…" button entirely. If Touch ID fails, the app stays hidden. No exceptions.

---

### Step 7 — Fixing the Bugs (The Hard Part)

**Initial overlay approach (discarded):** The first implementation used a full-screen `NSPanel` at `.screenSaver` level to cover the app's content while Touch ID ran. This caused:
- Content flashing through in Stage Manager
- An infinite lock loop — macOS's `SecurityAgent` (the biometric daemon) firing its own activation event, which triggered the handler again, which dismissed the overlay...
- Manual `activate()` calls causing Stage Manager to loop

**Final approach — hide, not cover:** Switched entirely to `NSRunningApplication.hide()`. No overlay, no custom UI, no artificial window management. The app just disappears the moment it's activated. Problems solved:

- No infinite loop: system auth agents use `.accessory`/`.prohibited` activation policy — a single `guard app.activationPolicy == .regular` filters them out completely
- No content flash: `hide()` is called as the very first action in the notification handler
- No Stage Manager loop: session flag absorbs the system's own reactivation event

---

### Step 8 — Stage Manager & Space Switching

**Behaviour by design:** AppLocker does not pre-hide locked apps when you switch spaces. If WhatsApp is open on Desktop 1 and you swipe to Desktop 2 and back, WhatsApp stays on Desktop 1 untouched — until it becomes the frontmost app again. At that moment, `didActivateApplicationNotification` fires, `hide()` runs, and Touch ID appears.

This means you don't need to re-click the Dock icon after returning to a space. The lock triggers automatically the moment focus lands on the protected app.

---

### Step 9 — Settings UI

The Settings window (opened from the menu bar) scans installed apps from:
- `/Applications`
- `/System/Applications`
- `/System/Applications/Utilities`
- `/Applications/Utilities`
- `~/Applications` (user-level, if it exists)

Each app shows with its icon, name, and bundle ID. A toggle switch locks or unlocks it. The lock list is persisted in `UserDefaults` so it survives restarts.

A **Launch at Login** toggle at the bottom uses `SMAppService` (macOS 13+) to register AppLocker as a login item — so it starts automatically in the background on every boot.

---

### Step 10 — Hiding the Menu Bar Icon with Ice

Since AppLocker has no Dock icon and no window, its only visible presence is the menu bar lock icon. To make it completely invisible to others (so they don't even know it exists, can't quit it from the menu bar, and can't change settings):

**[Ice](https://github.com/jordanbaird/Ice)** — a free, open-source menu bar manager — was used to move the AppLocker icon into the "Always Hidden" section. It never appears, even when the menu bar is expanded. The app runs entirely invisibly.

---

### Step 11 — CLI Controls

Since the menu bar icon is hidden, control is done from the terminal. Two aliases were added to `~/.zshrc`:

```bash
alias applocker="open /Applications/AppLocker.app"   # start it
alias quitlocker="killall AppLocker"                  # stop it
```

Load them once:
```bash
source ~/.zshrc
```

Then from any terminal:
```bash
applocker      # start AppLocker
quitlocker     # stop AppLocker
```

---

### Step 12 — Installing to /Applications

After each build in Xcode, copy the built app to `/Applications` so it behaves like a normal installed app (accessible from Spotlight, the aliases, etc.):

```bash
cp -R ~/Library/Developer/Xcode/DerivedData/AppLocker-*/Build/Products/Debug/AppLocker.app /Applications/
```

For a production build without debug symbols: **Product → Archive** in Xcode, then distribute/export the `.app`.

---

## Architecture

```
AppLockerApp.swift          @main entry, wires AppDelegate, no windows
AppDelegate.swift           Core: workspace monitoring, lock/unlock flow, menu bar
AuthManager.swift           LocalAuthentication wrapper, Touch ID only
LockManager.swift           Lock state as Set<String>, persisted in UserDefaults
SettingsView.swift          SwiftUI settings: app list, lock toggles, login item
Info.plist                  LSUIElement=true (no Dock icon), NSFaceIDUsageDescription
AppLocker.entitlements      Sandbox disabled (required for cross-app control)
```

### Lock / Unlock Flow

```
App activates (NSWorkspace notification)
  │
  ├─ activationPolicy != .regular?     → ignore (system daemon)
  ├─ not in locked set?                → ignore
  ├─ pendingRelaunchBundleIDs matches? → let through, start session (absorb cold-start activation)
  ├─ sessionUnlockedBundleID matches?  → let through (absorb Stage Manager re-focus)
  │
  └─ app.hide() + app.forceTerminate()  ← process is gone, no content, no dock dot
       │
       └─ Touch ID prompt (native, no custom UI)
            ├─ Success → pendingRelaunchBundleIDs.insert → NSWorkspace.openApplication (cold relaunch)
            └─ Failure → do nothing (app already dead, user must click to retry)
```

---

## For Others — Using AppLocker Without Building It

A pre-built `.app` is included in this repository as `AppLocker.zip`.

### Requirements
- macOS 13 (Ventura) or later
- A Mac with Touch ID

### Install

1. Download `AppLocker.zip` from this repo and unzip it
2. Move `AppLocker.app` to your `/Applications` folder
3. Since the app isn't notarized (no paid Apple Developer account), macOS will block it the first time. Remove the quarantine flag:
   ```bash
   xattr -cr /Applications/AppLocker.app
   ```
4. Launch it:
   ```bash
   open /Applications/AppLocker.app
   ```
5. A lock icon appears in your menu bar. Click it → **Settings** → toggle which apps to lock
6. Enable **Launch at Login** in Settings so it starts automatically on every boot

### CLI Shortcuts (optional)

Add to your `~/.zshrc`:
```bash
alias applocker="open /Applications/AppLocker.app"
alias quitlocker="killall AppLocker"
```
Then `source ~/.zshrc`.

### Hide the Menu Bar Icon (optional)

Use [Ice](https://github.com/jordanbaird/Ice) (free) to move the AppLocker icon to the "Always Hidden" section. The app will run completely invisibly — no Dock icon, no menu bar icon, no visible trace.

### How the Lock Works (and what to expect)

When you switch to a locked app, AppLocker **kills the process immediately** before prompting Touch ID. This means:

- No dock dot while the prompt is showing — the app is truly gone
- No way to peek at content through Stage Manager or dock clicks
- After a successful fingerprint, the app **cold-starts** (same as launching it fresh). For WhatsApp, Telegram, iMessage, etc. this is seamless — everything syncs from the server. For local-state apps (e.g. a text editor with unsaved work) the unsaved content would be lost, so keep that in mind when choosing what to lock
- Clicking **Cancel** or using "Use Password" (which won't work — biometrics only) on the Touch ID prompt leaves the app dead. Just click it in the dock to try again

### Notification Privacy (optional)

AppLocker cannot suppress notification content from other apps — this is a macOS system limitation. To prevent message previews from showing in notifications for a locked app (e.g. WhatsApp):

**System Settings → Notifications → [App] → Show Previews → Never**

The notification banner will still appear but will show only the app name, not the message content — same behaviour as Android's locked-app notifications.

---

## Limitations

- **No password fallback by design** — Touch ID only. If your Mac's Touch ID sensor is unavailable (lid closed, wet fingers), the app stays hidden until you can authenticate
- **Notification content** — cannot be suppressed programmatically; requires manual system setting per app
- **Every activation is caught** — launching an app fresh from Finder, Dock, or Spotlight triggers the lock exactly the same as switching to an already-running app; there is no way to bypass it by quitting and reopening
- **Not notarized** — requires the `xattr -cr` step on first install for other users

---

## Requirements (for building from source)

- macOS 13+ (Ventura or later)
- Xcode 16.4 (install via `xcodes install 16.4`)
- Apple ID (free — no paid developer account needed for local builds)
- App Sandbox must remain **disabled** in entitlements

---

## License

Built for personal use. Do whatever you want with it.
