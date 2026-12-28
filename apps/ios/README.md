# HompCord for iOS (MVP — Stage 1)

Нативний SwiftUI-клієнт (iOS 16.0+) поверх спільного Rust-ядра (`crates/homp_ffi` → `crates/discord` + `crates/homp_plugins`).

## Що реалізовано на етапі 1
- **Демо-режим** (працює офлайн без акаунта) та **живий вхід** через справжню `https://discord.com/login` у приватному `WKWebView` (`login-handoff.js` → `discord::http::page_request`).
- **iOS Keychain** для токенів (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) і `NSFileProtectionComplete` для локальних даних/кешу.
- Сервери, категорії, канали (з підтримкою `ShowHiddenChannels` і `MemberCount`), DM, повідомлення, відповіді (`NoReplyMention`), реакції, піни, пошук, профілі, вкладення (`PhotosPicker` + Files).
- **Усі 32 плагіни `homp_plugins`** із пошуком, закріпленням зірочкою, перемикачами та декларативними налаштуваннями.
- **Теми Vencord/BetterDiscord CSS** (`dark` / `ash` / `onyx`, `https://` до 2 МБ з `@import` до 12 / глибини 3, локальні `.css`, QuickCSS).
- **Безпечний плеєр embed-відео** (`WKWebView`, білий список хостів, лише після кліку).
- **App Lock** через Face ID / код-пароль (`LocalAuthentication`).

## Що заплановано на етап 2
- Голосові дзвінки та Go Live (`crates/voice` + `AVAudioSession` / `AVCaptureSession` / `ReplayKit` / `CallKit`).
- Офлайн-перекладач (`fxtranslate`).

## Збірка

```bash
# Непідписаний HompCord-iOS.ipa для iPhone (arm64, AltStore / SideStore / Sideloadly / TrollStore)
./scripts/build-ios.sh device

# Збірка для iOS Simulator (хост-архітектура Mac)
./scripts/build-ios.sh sim
```

## Попередження
HompCord — неофіційний клієнт і не пов’язаний із Discord Inc. Використання стороннього клієнта може порушувати умови використання Discord. Непідписаний `.ipa` призначений для некомерційного sideloading (ліцензія `PolyForm Noncommercial 1.0.0`).
