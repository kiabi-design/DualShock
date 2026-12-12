# Control4Free Android

Нативный Android-клиент для удалённого управления PS4 (DualShock 4) через WebRTC.
Порт iOS-приложения Control4Free.

## Возможности

- **Прямое WebRTC-соединение** с PS4 (HTTP-сигналинг + два DataChannel)
- **Сенсорный геймпад**: D-pad, ✕ ○ □ △, L1/R1/L2/R2, L3/R3, Share/Options/PS, тачпад (2 пальца, тап = клик), два виртуальных стика; мультитач, скольжение пальцем между кнопками
- **Редактор раскладки**: перетаскивание, размер и прозрачность каждой кнопки, скрытие/возврат, зеркальный переворот, сброс
- **Bluetooth/USB-геймпады**, **клавиатура** (с переназначением клавиш) и **мышь**
- **Гиро-руль**: наклон телефона → левый стик X (чувствительность, мёртвая зона, сглаживание, калибровка)
- **Вибрация**: отдача из игры + лёгкий клик по кнопкам
- **QR-код**: сканер (CameraX + ZXing) и генератор
- **Автопоиск PS4** в локальной Wi-Fi сети
- **Экран не гаснет** во время игры, полноэкранный режим
- **Русский / English** (переключается в настройках)

## Требования

- PS4 с запущенным **Control4Free**
- Android 7.0+ (API 24)
- Телефон и PS4 в **одной Wi-Fi сети** без изоляции клиентов; порты TCP + UDP 4264

## Сборка

Нужны JDK 17 и Android SDK (platform 34).

```bash
cd android
./gradlew assembleDebug     # app/build/outputs/apk/debug/app-debug.apk
./gradlew assembleRelease   # app/build/outputs/apk/release/app-release.apk
```

Обе сборки подписываются debug-ключом, поэтому APK сразу устанавливается
(`adb install` или сайдлоад). Для публикации в магазине подпишите своим ключом.

### CI

GitHub Actions (`.github/workflows/android.yml`) собирает APK на каждый пуш в `main`/`next`
и публикует их в релизе **android-latest** и как артефакт `Control4Free-APK`.

## Протокол

Два заранее согласованных (negotiated) DataChannel:

- `control` (id 0, надёжный, упорядоченный): JSON-RPC — `claim`, `leave`, `info`; уведомления `s` (статус), `v` (вибро), `e` (эхо/RTT), `error`
- `input` (id 1, без упорядочивания и ретрансляций): состояние геймпада

```json
{"method":"i","params":[pad, seq, buttons, lx,ly,rx,ry, l2,r2, touchCount,
  id1,x1,y1, id2,x2,y2, histCount, hist1_seq,hist1_btn, ...]}
```

Сигналинг: `GET http://<ip>:4264/`, затем `POST /rtc` с SDP-offer (`Content-Type: application/sdp`);
тело ответа — SDP-answer.

## Лицензия

MIT
