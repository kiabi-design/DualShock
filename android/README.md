# Control4Free Android

Нативный Android-клиент для удалённого управления PS4 (DualShock 4) через WebRTC.
Полный порт iOS-приложения [Control4Free](https://github.com/kiabi-design/dualshock).

## Возможности

- **Прямое WebRTC-соединение** с PS4 (без прокси, как на iOS)
- **20 сенсорных элементов**: D-pad, 4 кнопки действий, L1/R1/L2/R2, L3/R3, Share/Options/PS, тачпад (2 пальца, тап = клик), два виртуальных стика
- **Редактор раскладки**: перетаскивание, изменение размера (щипок), скрытие/восстановление кнопок, прозрачность каждой кнопки, сброс к дефолту, переворот панели
- **Bluetooth-геймпады** (GameController API)
- **Клавиатура и мышь** с полной перенастройкой клавиш
- **Гиро-руль**: наклон телефона → левый стик X (для гонок), с настройкой чувствительности, мёртвой зоны и сглаживания
- **Вибрация**: отдача из игры (два мотора) + лёгкий клик по кнопкам (вкл/выкл)
- **QR-код** для быстрого подключения (сканер камеры + генератор)
- **Автопоиск PS4** в локальной Wi-Fi сети
- **Экран не гаснет** во время игры
- **Русский/Английский** интерфейс

## Требования

- **PS4** с установленным **Control4Free** (через GoldHEN)
- **Android 7.0+** (API 24)
- Телефон и PS4 в **одной Wi-Fi сети** (без изоляции клиентов)
- Порты: TCP 4264 + UDP 4264

## Сборка

```bash
# Клонирование
git clone https://github.com/your-repo/control4free-android.git
cd control4free-android

# Сборка Debug APK
./gradlew assembleDebug

# Сборка Release APK (неподписанного)
./gradlew assembleRelease
```

APK будет в `app/build/outputs/apk/debug/` или `release/`.

Установка: через **APK Installer**, **adb install**, или сайдлоад.

## CI/CD

GitHub Actions автоматически собирает APK при пуше в `main`/`next`.
Артефакты: `Control4Free-Debug.apk` и `Control4Free-Release.apk`.

## Архитектура

```
app/
├── data/              # Реализации репозиториев
│   ├── webrtc/        # PS4Client (WebRTC, протокол)
│   ├── network/       # Discovery (скан /24 сети)
│   ├── input/         # InputRepository (геймпад/клавиатура/мышь/гиро)
│   ├── haptics/       # Вибрация
│   ├── qr/            # QR скан/генерация
│   └── prefs/         # Layout & Preferences (DataStore/SharedPrefs)
├── domain/            # Модели и интерфейсы репозиториев
├── presentation/      # Compose UI + ViewModels (MVI)
│   ├── connect/       # Экран подключения
│   ├── padselect/     # Выбор слота контроллера
│   ├── controller/    # Основной геймпад
│   ├── settings/      # Настройки
│   └── keymapping/    # Переназначение клавиш
└── common/di/         # Koin + Hilt модули
```

## Протокол

Сообщения между телефоном и PS4 идут через **два WebRTC DataChannel**:
- `control` (id 0) — надёжный, упорядоченный: JSON-RPC (`claim`, `leave`, `info`, `s` — статус)
- `input` (id 1) — неупорядоченный, без ретрансляций: ввод ~120 Гц

Формат ввода (канал `input`):
```json
{"method":"i","params":[pad, seq, buttons, lx,ly,rx,ry, l2,r2, touchCount,
  id1,x1,y1, id2,x2,y2, histCount, hist1_seq,hist1_btn, ...]}
```

## Лицензия

MIT — см. [LICENSE](LICENSE).