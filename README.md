# PI Keeper

[![GitHub Sponsors](https://img.shields.io/badge/GitHub%20Sponsors-%D0%BE%D1%82%20%245-EA4AAA?labelColor=24292f&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/davnozdu) [![PayPal](https://img.shields.io/badge/PayPal-%D0%BF%D0%BE%D0%B4%D0%B4%D0%B5%D1%80%D0%B6%D0%B0%D1%82%D1%8C%20%D0%BF%D1%80%D0%BE%D0%B5%D0%BA%D1%82-00457C?labelColor=0070ba&logo=paypal&logoColor=white)](https://paypal.me/davnozdu) [![ЮMoney](https://davnozdu.github.io/support/badges/yoomoney.svg)](https://yoomoney.ru/to/41001241988579)

A tiny KernelSU / Magisk / APatch module that keeps Play Integrity green on a
rooted phone whose bootloader is unlocked.

It does three things and then stays out of the way:

1. **Turns off Pixel prop spoofing.** Play Integrity on Android 13+ binds the
   verdict to the hardware key attestation. When the build fingerprint is
   spoofed to another device (e.g. Integrity Box's Pixel 6a Canary print)
   while Tricky Store attests the real device, Google rejects the mismatch and
   only `MEETS_BASIC_INTEGRITY` comes back. Every `spoof*` switch in
   `integrity.box.prop` is kept at `0`, including after the other module
   rewrites or reinstalls the file.
2. **Rotates the RKP keybox.** Reads the Specter catalog
   (`rawbin.dpejoh.com/catalog`), skips entries that are revoked or
   soft-banned, refuses keyboxes whose leaf serial is on Google's attestation
   revocation list, installs the freshest one into
   `/data/adb/tricky_store/keybox.xml`, clears Tricky Store's `key_db` and
   restarts Tricky Store. It rotates 48h before the installed keybox expires
   and immediately when a Play Integrity check fails.
3. **Verifies the verdict.** Runs *Play Integrity API Checker*
   (`gr.nikolasspyr.integritycheck`) through `uiautomator`, reads its JSON
   response and checks for `MEETS_DEVICE_INTEGRITY`. If a fresh keybox does
   not restore the verdict, the previous keybox is put back. Only runs while
   the screen is unlocked, so it never fights the lockscreen.
4. **Hides debugging from Google Wallet only.** Wallet warns ("USB debugging
   is on") and can refuse tap-to-pay while `Settings.Global.ADB_ENABLED` is
   set. A detached watcher (`scripts/walletwatch.sh` + `scripts/wallet.sh`)
   reacts to activity events in the logcat `events` buffer (with a 30 s top
   activity poll as a safety net): while Wallet is in the foreground the real
   values of `adb_enabled`, `adb_wifi_enabled` and `development_settings_enabled`
   are saved and the flags are set to `0`; 5 s after Wallet leaves they are
   put back. Developer options and USB debugging stay on for everything else,
   and nothing is injected into any app process.
   `touch /data/adb/pi-keeper/allow_adb` suspends the watcher for an hour;
   `echo 0 > /data/adb/pi-keeper/wallet.ctrl` turns it off for good.

There is a manual **Action** button (KernelSU/Magisk module action): it redoes
all of the above right now — useful if something broke and you don't want to
wait for the next tick.

State and the log live in `/data/adb/pi-keeper/`:

    /data/adb/pi-keeper/pi-keeper.log      what happened and when
    /data/adb/pi-keeper/installed.meta     current keybox serial/expiry/source
    /data/adb/pi-keeper/tried.txt          serials that failed the verdict
    /data/adb/pi-keeper/keybox.pre_rotate.xml   rollback copy
    /data/adb/pi-keeper/integrity.box.prop.bak  original prop file backup

## Requirements

- KernelSU (or Magisk/APatch) with Zygisk enabled (the prop spoof switch it
  guards belongs to Integrity Box's Zygisk hook).
- **Tricky Store** module installed with `com.google.android.gms!` in
  `target.txt` (generate-certificate mode is normal on OnePlus, where TEE
  refuses keygen while the bootloader is unlocked).
- Optional: Integrity Box (`integrity.box.prop` to guard) and *Play Integrity
  API Checker* (for verdict verification). Missing pieces are skipped, not
  fatal.

Limitation: tap-to-pay itself runs in a background service; if Wallet checks ADB
there while the app is not in the foreground, the per-app hide cannot help.

Note: replacing a keybox makes Tricky Store drop its stored keys, which can
sign Google apps out once. PI Keeper only does that when the keybox is really
about to expire or the verdict is already broken.

## Install

1. Download the latest `pi-keeper-v*.zip` from the [latest release](../../releases/latest).
2. KernelSU / Magisk → Modules → Install from storage → pick the zip → reboot.
3. Check `/data/adb/pi-keeper/pi-keeper.log` after a couple of minutes.

## How it works

    post-fs-data.sh   zeroes the spoof switches before zygote/GMS start
    service.sh        waits for boot, then once an hour:
                        wallet_ensure (start the Wallet watcher if it is down)
                        guard_spoof   (re-zero if Integrity Box rewrote the file)
                        tick          (keybox expiry, daily verdict check, rotation; 15-min timeout)
    scripts/walletwatch.sh   detached Wallet foreground watcher
    action.sh         manual "force refresh" (Action button)
    scripts/*.sh      common helpers, spoof guard, wallet guard, keybox logic, verdict check
    scripts/leafserial.awk   extracts the leaf certificate serial from DER

The catalog lookup also fills `installed.meta` from the leaf serial, so a
keybox installed by another module is still tracked for expiry.

## Files it touches

- `/data/adb/modules/integrity-box/integrity.box.prop` — only the `spoof*` lines
- `/data/adb/tricky_store/keybox.xml`, `/data/adb/tricky_store/key_db/`
- `Settings.Global`: `adb_enabled`, `adb_wifi_enabled`, `development_settings_enabled`
  — lowered only while Google Wallet is in the foreground, restored on leave
- `/data/adb/pi-keeper/*` — own state (including `allow_adb`, `wallet.ctrl`)

Nothing else is modified, and uninstalling removes the state directory.

## Battery / how often it runs

- The loop is one `sleep 3600` (an hour) and uses no wakelock, so it sleeps
  along with the phone. Each pass is a few greps on small files — no network.
- Network is touched at most every 6 hours (catalog/CRL refresh, and only when
  a check or rotation actually needs it).
- The Play Integrity verdict is checked at most once a day, and only while the
  screen is on (so it never wakes the phone or fights the keyguard). That run
  is the only visible cost: the checker app opens for ~15 seconds.
- Keybox rotation happens only when the installed keybox is within 48 hours of
  expiry and the catalog has a longer-lived one, or when the verdict is lost.
- The Wallet watcher sits on the logcat `events` stream (a blocking read, no
  polling loop, no wakelock) plus one `dumpsys activity` every 30 s while the
  phone is awake; it does nothing at all while Wallet is not opened.

## License

MIT

## Поддержать проект

Проект делается в свободное время и бесплатно. Если он сэкономил вам время — можно отблагодарить:

[![GitHub Sponsors](https://img.shields.io/badge/GitHub%20Sponsors-%D0%BE%D1%82%20%245-EA4AAA?labelColor=24292f&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/davnozdu) [![PayPal](https://img.shields.io/badge/PayPal-%D0%BF%D0%BE%D0%B4%D0%B4%D0%B5%D1%80%D0%B6%D0%B0%D1%82%D1%8C%20%D0%BF%D1%80%D0%BE%D0%B5%D0%BA%D1%82-00457C?labelColor=0070ba&logo=paypal&logoColor=white)](https://paypal.me/davnozdu) [![ЮMoney](https://davnozdu.github.io/support/badges/yoomoney.svg)](https://yoomoney.ru/to/41001241988579)

Спонсорство по желанию: код и релизы остаются открытыми для всех.
