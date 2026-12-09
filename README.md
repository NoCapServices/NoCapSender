# NoCapSender

**Share anything. Simple. Fast. Without limits.**  
Built by **NoCap Services** — a 100% offline, subscription-free, end-to-end encrypted local file and text sharing app for **Windows** and **Android**.

---

## Philosophy: The NoCap Services Promise

- **100% Subscription-Free:** No paywalls, no pro tiers, no ads, no accounts or logins.
- **No Artificial Caps:** No file-size limits, no daily quotas, and no artificial speed throttling—your local Wi-Fi hardware bandwidth is the only limit.
- **100% Offline & Air-Gapped:** Zero internet relays, zero cloud servers, zero external STUN/TURN servers, and zero telemetry.

---

## Features

- **Cross-Platform Windows ↔ Android Transfers:** Clean adaptive monochrome UI (`Light`, `Dark`, and `System` modes) with browser-style Back/Forward navigation on Windows (`Alt + Left` / `Alt + Right`, mouse side-buttons) and responsive single/two-column layouts.
- **Multi-Gigabyte Chunked Streaming:** Streams `128 KB` file chunks directly from disk via `RandomAccessFile` (zero full-file RAM buffering) with real-time `MB/s` speed, ETA, instant cancel, and full-file `SHA-256` verification.
- **Smart Link Negotiation & Dual-Band Hotspot:** Automatically negotiates in priority order:
  1. Existing verified socket / same-network direct TCP
  2. Wi-Fi Direct (P2P)
  3. Automatic temporary **5 GHz** (or **2.4 GHz** fallback) local hotspot
- **Offline QR Pairing:** Spin up an ephemeral hotspot with a CSPRNG 24-character WPA passphrase and a `120-second` single-use QR token when broadcast discovery is blocked.
- **Android-to-Windows Live Typing (`Text`):** Use your Android system keyboard to stream encrypted keystrokes and text blocks directly into the focused Windows application via native Win32 `SendInput` (`KEYEVENTF_UNICODE`).
- **Windows Productivity:** Drag-and-drop files and `Ctrl + V` file/image clipboard paste on Send.

---

## Zero-Trust Security Architecture

Every transfer and keystroke session is protected end-to-end without trusting local networks or IP addresses:

- **Hardware-Backed Identity (`Ed25519` + TOFU Pinning):** Generates a 256-bit `Ed25519` keypair on first launch stored in **Android Keystore** and **Windows DPAPI / Credential Locker**. Saved peers are pinned strictly by cryptographic public key fingerprint.
- **Ephemeral Forward Secrecy (`X25519` + `HKDF-SHA256`):** Fresh single-use `X25519` keypairs are created in RAM per session, authenticated with `Ed25519` signatures, bound to the full handshake transcript hash, and zeroized immediately on disconnect.
- **Authenticated Encryption (`ChaCha20-Poly1305`):** Every binary frame uses `ChaCha20-Poly1305` AEAD with strictly incrementing 64-bit counter nonces (`0, 1, 2...`) to block tampering and replay attacks.
- **Manual MITM Verification (6-Digit SAS):** Displays a transcript-derived 6-digit Short Authentication String on unknown peers before accepting transfers.
- **Path-Traversal Sandboxing & Rate Limiting:** Incoming filenames are sanitized (`path.basename`, stripping `../`, null bytes, and drive letters) so files never escape the configured Save location, and peers are rate-limited after 3 failed handshakes.

---

## Honest Permissions

| Platform / Permission | Flag / Scope | Exact Usage |
|---|---|---|
| Android `NEARBY_WIFI_DEVICES` | `neverForLocation` | Android 13+ local Wi-Fi Direct & `LocalOnlyHotspot` without GPS location |
| Android `BLUETOOTH_SCAN` / `CONNECT` / `ADVERTISE` | `neverForLocation` | On-demand BLE discovery beacons while Send/Receive/Text is open |
| Android `ACCESS_FINE_LOCATION` | `maxSdkVersion="32"` | Required by Android 12 and below for Wi-Fi/BLE peer scan; GPS is never read |
| Android `CAMERA` | On-demand | Active only when you open the **Scan QR** tab |
| Android `READ_MEDIA_*` / Storage | User-selected | Reads only files you select and saves incoming files in your Save folder |
| Windows `SendInput` & Private Firewall | Local host | Injects Android-relayed typing into focused windows and allows LAN TCP/UDP (`48290`/`48291`) |

---

## Downloads

Grab the latest pre-built binaries from the **[GitHub Releases](../../releases)** page:

### Windows (`.exe` ZIP)
1. Download `NoCapSender-v1.0.0-Windows-x64.zip`.
2. Extract the entire archive into a folder (keep `NoCapSender.exe`, `.dll` files, and `data/` together).
3. Run `NoCapSender.exe` and allow Windows Defender Firewall on **Private** networks when prompted.

### Android (`.apk`)
1. Download `NoCapSender-v1.0.0-release.apk` on your Android device (Android 8.0 / API 26+).
2. Tap the APK to install (enable **Install unknown apps** if prompted).
3. Launch **NoCapSender** and approve Wi-Fi / Bluetooth discovery when prompted.

---

## Building from Source

```bash
# 1. Fetch dependencies
flutter pub get

# 2. Run static analysis and all unit / integration / widget tests
flutter analyze
flutter test

# 3. Build release binaries
flutter build windows --release   # -> build/windows/x64/runner/Release/NoCapSender.exe
flutter build apk --release       # -> build/app/outputs/flutter-apk/NoCapSender-v1.0.0-release.apk
```

---

## License

Licensed under the [MIT License](LICENSE) — Copyright (c) 2026 **NoCap Services**.
