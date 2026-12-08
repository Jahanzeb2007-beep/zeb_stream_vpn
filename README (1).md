<div align="center">

<img src="assets/icon/icon.png" width="110" alt="ZEB Stream VPN logo" />

# ZEB Stream VPN

**A fast, focused VPN made for streaming — it protects only the app you choose, and leaves the rest of your phone alone.**

![Platform](https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/built%20with-Flutter-02569B?logo=flutter&logoColor=white)
![Engines](https://img.shields.io/badge/engines-sing--box%20%2B%20OpenVPN-0A9DAA)
![License](https://img.shields.io/badge/license-GPL--3.0-blue)

*Developed by **Muhammad Jahanzeb***

</div>

---

## ✨ What is it?

ZEB Stream VPN is a lightweight Android VPN client built around one idea: **send only your streaming app through the VPN**.

Switch it on, open **ZEB Player**, and the player sees the internet from the country of the server you picked — so you can watch content from another country. Every other app on your phone (banking, WhatsApp, games…) keeps using your normal connection at full speed.

## 🎯 Why you will like it

| Benefit | What it means for you |
|---|---|
| 🎬 **Streaming mode (per-app VPN)** | Only `com.zeb.player` goes through the VPN. Other apps are untouched. |
| ⚡ **Faster everyday use** | No slow-down for the apps that don't need a VPN. |
| 🏦 **No broken apps** | Banking and payment apps that dislike VPNs keep working normally. |
| 🔋 **Lower battery and data use** | Much less traffic passes through the tunnel. |
| 🌍 **Pick the country** | Choose a server in the country whose content you want. |
| 🧩 **Two engines in one app** | Modern protocols (sing-box) **and** classic OpenVPN. |
| 🆓 **Free servers built in** | One tap loads the public **VPN Gate** server list. |
| 🔒 **Private by design** | No account, no tracking, no ads. Everything is stored only on your phone. |

## 🔌 Supported servers

**sing-box engine** — add your own server or a provider's subscription:

`VLESS` · `VMess` · `Trojan` · `Shadowsocks` · `Hysteria2` · `TUIC` · `WireGuard`

**OpenVPN engine**

- **VPN Gate** public servers — loaded with one tap, grouped by country
- Your own **`.ovpn`** file — paste its text and it is added

You can add servers by pasting links, importing a subscription URL, scanning a QR code, or pasting a config.

## 🚀 Quick start

1. Install the APK and open **ZEB Stream VPN**.
2. Go to **Servers**:
   - tap the 🌐 button to load free **VPN Gate** servers, **or**
   - tap **＋** to add your own link / subscription / QR / `.ovpn`.
3. Pick a server (use the country chips to filter) — or choose *Automatic (fastest)* for sing-box servers.
4. Press the big **power button** and allow the VPN permission.
5. Tap **Open ZEB Player** and enjoy.

> The streaming app is `com.zeb.player` by default. If your player has a different package name, change it in **Settings → App package name**.

## ⚙️ Settings

- **Streaming mode** (per-app) or **Whole phone mode**
- **DNS** — Cloudflare, Google, Quad9 or AdGuard, over DoH or DoT
- **Block QUIC** — helps when video stutters
- **Kill switch** (sing-box servers)
- **Background running** and battery-optimisation shortcut
- **Subscription refresh** and **speed test** with a "Use fastest" shortcut

## 🧭 How it works

```
          ┌──────────────────────── ZEB Stream VPN ────────────────────────┐
          │                                                                 │
 ZEB Player ──►  Android VpnService (only this app is allowed in)           │
          │            │                                                    │
          │     ┌──────┴───────┐                                            │
          │     │ sing-box     │  VLESS / VMess / Trojan / SS / Hy2 / ...   │
          │     │   — or —     │                                            │
          │     │ OpenVPN      │  VPN Gate / .ovpn                          │
          │     └──────┬───────┘                                            │
          └────────────┼────────────────────────────────────────────────────┘
                       ▼
                 Server in another country ──► Internet

 All other apps ─────────────────────────────────────────────► Internet (direct)
```

Only one engine runs at a time. When you pick a server of the other kind while connected, the app reconnects for you.

## 📝 Good to know (honest notes)

- **Speed depends on the server.** Free public servers (VPN Gate) are run by volunteers: they can be slow, crowded, or offline, and some streaming services block them. If one fails, pick another.
- **For HD streaming**, a private VPS in the target country (VLESS-Reality / Hysteria2 / WireGuard) or a good paid subscription is far more reliable.
- **Privacy:** a server operator can see the traffic of the app that goes through it. Don't send sensitive logins through public servers.
- **Kill switch and Automatic (fastest)** work with sing-box servers only.
- If `vpngate.net` is blocked on your network, try another network or paste a `.ovpn` file.

## 🛠️ Build it yourself (from your phone, with GitHub)

1. Create a GitHub repository and upload the project zip to the repository root.
2. Add the `unzip.yml` and `build-apk.yml` files under `.github/workflows/`.
3. The zip is unpacked automatically. Then open **Actions → Build ZEB Stream VPN APK → Run workflow**.
4. After 10–20 minutes the signed **release APK** appears under **Releases**. `arm64-v8a` fits most phones.

The build uses Flutter (stable), Java 17 and Node 24, signs the APK with a release key (never the debug key), and downloads the large sing-box engine itself with a hash check.

## 🧱 Tech stack

- **Flutter / Dart** — user interface
- **sing-box** (via `flutter_singbox_client`) — modern proxy protocols
- **ics-openvpn** (via `openvpn_flutter`) — OpenVPN
- **Android `VpnService`** with per-app routing
- Local storage with `shared_preferences`

```
lib/
├── core/        link parser, sing-box config builder, OpenVPN / VPN Gate parser
├── services/    VPN controller (both engines), storage, native bridge
└── ui/          Home, Servers, Settings, Add server, QR scan
```

## 🙏 Credits

ZEB Stream VPN stands on the shoulders of great open-source work:

- [sing-box](https://github.com/SagerNet/sing-box) by SagerNet
- [flutter_singbox_client](https://github.com/amir-zr/flutter_singbox_client) by Amir Ziari
- [ics-openvpn](https://github.com/schwabe/ics-openvpn) and [openvpn_flutter](https://github.com/nizwar/openvpn_flutter)
- [VPN Gate](https://www.vpngate.net/) — public relay servers by the University of Tsukuba and its volunteers

## 📄 License

Released under the **GNU General Public License v3.0**. See [`LICENSE`](LICENSE).

Because the app includes GPL-3.0 components, if you share the APK with others, the source code must be made available to them too.

## 👤 Author

**Muhammad Jahanzeb** — idea, design and development of ZEB Stream VPN.

---

<div dir="auto">

### 🇮🇳🇵🇰 हिंदी / اردو सार

**ZEB Stream VPN** एक हल्का Android VPN है जो सिर्फ़ आपके स्ट्रीमिंग ऐप (ZEB Player) का ट्रैफ़िक VPN से भेजता है, बाकी फ़ोन नॉर्मल चलता है। इसमें sing-box और OpenVPN दोनों इंजन हैं, और VPN Gate के फ्री सर्वर एक टैप में लोड हो जाते हैं। फ्री सर्वर धीमे हो सकते हैं। HD के लिए अपना VPS या अच्छा paid सर्वर लें।

*बनाने वाला: **मुहम्मद जहाँज़ेब***

</div>
