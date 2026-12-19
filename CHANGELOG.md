# Changelog

## v1.1.1

Bug-fix release.

- Wallet: saving/restoring the debug flags is serialized with a lock (a race could
  leave USB debugging off for good); single watcher instance is atomic; the poller
  dies with the watcher; `allow_adb` / `wallet.ctrl=0` take effect while Wallet is
  open; uninstall restores the flags after boot instead of silently failing.
- Keybox: a failed rotation without any candidate no longer wipes `key_db` or
  restarts Tricky Store; `installed.meta` is restored on rollback; checker UI
  errors no longer blacklist keyboxes; CRL / `tried.txt` use the decoded serial;
  leaf serial taken from the first certificate only; install checks `cp`;
  expiry parsed as UTC (fractional seconds tolerated); catalog parsing tolerates
  whitespace; retries after a failed check are at least 6 h apart.
- `action.sh` and the hourly tick are serialized by a lock.
- Checker: no taps / BACK unless the checker is the foreground app; leftovers are
  cleaned after a tick timeout.
- Spoof guard: matches keys with digits/underscore, separate backup per file, no
  pointless `killall`/`sleep` during post-fs-data.
- Known limitation: Wallet's tap-to-pay runs in a background service; if it checks
  ADB while the app is not in the foreground, the per-app hide cannot help.

## v1.1.0

- Per-app debugging hide for Google Wallet: a detached watcher (`scripts/wallet.sh`,
  `scripts/walletwatch.sh`) reacts to activity events in the `events` logcat
  buffer (and polls the top activity every 20 s as a safety net). When Wallet
  comes to the foreground it saves the real values and sets `adb_wifi_enabled`,
  `development_settings_enabled`, `adb_enabled` to 0; 5 s after Wallet leaves
  they are restored. Developer options and USB debugging stay on for
  everything else.
- Global `hide_debug` (and `scripts/quiet.sh`) removed: the flags are no longer
  forced to 0 system-wide.
- `wallet.ctrl` containing `0` disables the watcher; `allow_adb` (one hour)
  suspends it; the watcher is restarted by the hourly loop if it ever dies.

## v1.0.3

- `hide_debug` moved fully to the service stage (the settings provider is not
  up yet during post-fs-data) and now reads all three flags with one
  `settings list global` call.
- `tick()` runs under `timeout 900` so a stuck UI/network step cannot freeze
  the hourly guard loop.

## v1.0.2

- Hides debugging from apps: `adb_enabled`, `adb_wifi_enabled` and
  `development_settings_enabled` are forced to 0 (post-fs-data, boot, hourly),
  because Google Wallet warns about USB debugging / refuses tap-to-pay.
- `allow_adb` grace marker (one hour) and a 15-minute settle window after any
  manual settings change, so adb still works for maintenance.

## v1.0.1

- Loop is hourly instead of every 20 minutes; the verdict check only runs while
  the screen is awake, so nothing wakes the phone or touches the keyguard.
- README: battery / cadence section.

## v1.0.0

- Zeroes every `spoof*` switch in Integrity Box's `integrity.box.prop` so the
  build fingerprint matches the hardware key attestation again (this is what
  restores `MEETS_DEVICE_INTEGRITY` + `MEETS_STRONG_INTEGRITY`).
- Rotates the Tricky Store RKP keybox from the Specter catalog: filters
  revoked/soft-banned entries, checks the leaf serial against Google's
  attestation revocation list, installs, clears `key_db`, restarts Tricky
  Store, and rolls back if the verdict does not come back.
- Runs Play Integrity API Checker through `uiautomator` to verify the verdict
  after boot (daily) and after every keybox change.
- Action button: force refresh (re-guard props + fetch the freshest keybox now).
