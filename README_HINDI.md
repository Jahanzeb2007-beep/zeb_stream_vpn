# ZEB Stream VPN — इस्तेमाल और बिल्ड की गाइड

सिर्फ़ ZEB Player की स्ट्रीमिंग के लिए बना VPN क्लाइंट (इंजन: sing-box 1.14 + OpenVPN).
ऐप ऑन करो तो बैकग्राउंड में चलता रहता है, ऑफ़ करो तो बंद। सिर्फ़ ZEB Player का ट्रैफ़िक VPN से जाता है, बाकी फ़ोन नॉर्मल रहता है।

## GitHub पर बिल्ड (फ़ोन से)

1. नया GitHub रेपो बनाओ (जैसे `ZEB-Stream-VPN`)।
2. `zeb_stream_vpn.zip` के अंदर की सारी फ़ाइलें रेपो में अपलोड करो (वही unpack तरीका जो ZEB Player में इस्तेमाल करते हो)।
3. अलग से दी गई `build-apk.yml` फ़ाइल को रेपो में `.github/workflows/build-apk.yml` नाम से अपलोड करो।
4. रेपो में **Actions → Build ZEB Stream VPN APK → Run workflow** दबाओ।
5. 10-20 मिनट बाद APK **Releases** में (या Actions के Artifacts में) मिलेगा। सिर्फ़ एक APK (`ZEB-Stream-VPN.apk`) बनती है, जो Vivo Y15s (Android 11) पर चलती है।

95 MB वाला sing-box इंजन अपलोड करने की ज़रूरत नहीं: बिल्ड के दौरान GitHub अपने आप वही पक्का वर्शन उतार लेता है (हैश चेक हो चुका है)।
यह प्रोजेक्ट GPL-3.0 है (प्लगइन की वजह से), इसलिए सोर्स कोड APK पाने वालों को उपलब्ध रखना होता है।

## सर्वर कैसे जोड़ें

Servers टैब → ऊपर `+`:
- लिंक पेस्ट करो: `vless://`, `vmess://`, `trojan://`, `ss://`, `hy2://`, `tuic://`, `wg://` (एक लाइन में एक)
- WireGuard की `.conf` का टेक्स्ट या sing-box JSON भी चलता है
- Subscription URL (provider का लिंक)
- QR कोड स्कैन

## OpenVPN और VPN Gate

- Servers टैब में ऊपर 🌐 (globe) बटन दबाओ: VPN Gate के फ्री पब्लिक OpenVPN सर्वर की लिस्ट अपने-आप आ जाती है (हर देश के टॉप सर्वर)।
- ऊपर देश के चिप्स से अपनी पसंद का देश चुनो, फिर सर्वर पर टैप करो और पावर बटन दबाओ।
- अपनी `.ovpn` फ़ाइल का पूरा टेक्स्ट "Add servers" में पेस्ट करने से वह भी जुड़ जाती है।
- OpenVPN अलग इंजन है। एक समय पर सिर्फ़ एक ही चलता है (sing-box या OpenVPN)। सर्वर बदलने पर ऐप अपने-आप दोबारा कनेक्ट करता है।
- Per-app (सिर्फ़ ZEB Player) मोड OpenVPN में भी चलता है।
- ध्यान दो: Kill switch और Automatic (fastest) सिर्फ़ sing-box सर्वर पर काम करते हैं। VPN Gate के सर्वर फ्री volunteers चलाते हैं, इसलिए धीमे हो सकते हैं और कुछ बंद मिलेंगे। एक न चले तो दूसरा चुनो।
- अगर vpngate.net आपके नेटवर्क पर ब्लॉक है तो दूसरा नेटवर्क/Wi-Fi आज़माओ।

## स्पीड और HD के लिए ज़रूरी बात

ऐप की स्पीड आपके **सर्वर** पर निर्भर है। मुफ़्त/पब्लिक सर्वर धीमे होते हैं और Netflix जैसी सेवाएँ उन्हें अक्सर ब्लॉक कर देती हैं।
HD स्ट्रीमिंग के लिए उस देश का अपना VPS (VLESS-Reality / Hysteria2 / WireGuard) या अच्छा paid subscription लें।
ऐप में स्पीड बढ़ाने वाली चीज़ें: Automatic mode (इंजन खुद सबसे तेज़ सर्वर चुनता है), Servers टैब में स्पीड टेस्ट और "Use fastest" (बिजली का निशान), Block QUIC (अगर वीडियो अटके), DNS चुनाव।

## सेटिंग्स में

- ZEB Player का पैकेज नाम बदलने की जगह (डिफ़ॉल्ट `com.zeb.player`; सही नाम ZEB Player की `build.gradle.kts` में `applicationId` में है)
- DNS: Cloudflare / Google / Quad9 / AdGuard, DoH या DoT
- Kill switch, बैकग्राउंड में चलते रहने की अनुमति, subscription refresh
