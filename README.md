# AR Room и Кристальный квест

Два мобильных приложения дополненной реальности по дисциплине «Виртуальная и дополненная реальность (VR/AR)», Ташкентский университет информационных технологий имени Ал-Хоразмий.

**Автор:** Бердиев Мустафо, поток SMMr 036-23

| Проект | Что это | Платформы |
|---|---|---|
| **AR Room** | Размещение 3D-моделей мебели в реальной комнате (аналог IKEA Place) | iPhone, Android |
| **Кристальный квест** | AR-игра: робот собирает монеты и кристаллы на поле, стоящем на столе или полу | iPhone |

## ⬇️ Скачать

**[Последний релиз со всеми файлами →](https://github.com/mustafoberdiyev/ar-room/releases/latest)**

| Файл | Для чего |
|---|---|
| [ARRoom.ipa](https://github.com/mustafoberdiyev/ar-room/releases/latest/download/ARRoom.ipa) | AR Room для iPhone |
| [ARGame.ipa](https://github.com/mustafoberdiyev/ar-room/releases/latest/download/ARGame.ipa) | Кристальный квест для iPhone |
| [ARRoom-android.apk](https://github.com/mustafoberdiyev/ar-room/releases/latest/download/ARRoom-android.apk) | AR Room для Android |
| Source code (zip) | Исходный код — в том же релизе или кнопка **Code → Download ZIP** |

---

## AR Room

Камера находит пол, пользователь выбирает предмет из каталога и ставит его в комнату в натуральную величину. Объекты можно перемещать пальцем, поворачивать и масштабировать двумя пальцами или кнопками, ставить несколько сразу, удалять и сохранять снимок в «Фото».

<p>
<img src="docs/screenshots/room-1-search.jpg" width="200" alt="Поиск поверхности">
<img src="docs/screenshots/room-2-chair.jpg" width="200" alt="Кресло и панель редактирования">
<img src="docs/screenshots/room-3-set.jpg" width="200" alt="Диван, тумба и пуф">
<img src="docs/screenshots/room-4-photo.jpg" width="200" alt="Сохранённый снимок">
</p>

- **Каталог:** 13 моделей — 9 фотореалистичных предметов мебели [Poly Haven](https://polyhaven.com) (CC0) и 4 предмета из Apple AR Quick Look Gallery
- **Реалистичность:** PBR-текстуры, освещение по карте окружения, тени на полу (iOS 18+), перекрытие людьми и реальными предметами (LiDAR)
- **iOS:** Swift, SwiftUI, ARKit, RealityKit — папка [`ios/`](ios/)
- **Android:** Kotlin, Jetpack Compose, ARCore, SceneView — папка [`app/`](app/)

## Кристальный квест

На стол или пол ставится круглое игровое поле. Касанием экрана игрок ведёт робота: монета — 10 очков, кристалл — 25, звезда — 50 очков и +10 секунд. Бочки отнимают жизни, камни и пни преграждают путь. Собрал всё — дойди до сундука. Три уровня, таймер, звуки, пауза, рекорд.

<p>
<img src="docs/screenshots/game-1-menu.jpg" width="200" alt="Главное меню">
<img src="docs/screenshots/game-2-field.jpg" width="200" alt="Игровое поле">
<img src="docs/screenshots/game-3-play.jpg" width="200" alt="Игра в процессе">
<img src="docs/screenshots/game-4-level.jpg" width="200" alt="Уровень пройден">
</p>

- **3D-объекты:** робот (Apple), монеты, кристаллы, звёзды и поле созданы в коде; сундук, бочка, камни, пень — Poly Haven (CC0)
- **Технологии:** Swift, SwiftUI, ARKit, RealityKit, AVFoundation — папка [`game/`](game/)

---

## Как установить

### iPhone (iOS 16 и новее)

Файлы `.ipa` неподписанные: при установке их подписывает ваш собственный Apple ID (подойдёт бесплатный).

1. Установите на компьютер [Sideloadly](https://sideloadly.io) (Windows или macOS). На Windows нужен также iTunes с сайта Apple, не из Microsoft Store.
2. Скачайте нужный `.ipa` из [релиза](https://github.com/mustafoberdiyev/ar-room/releases/latest).
3. Подключите iPhone кабелем, разблокируйте и нажмите «Доверять этому компьютеру».
4. В Sideloadly выберите iPhone, введите Apple ID, перетащите `.ipa` и нажмите **Start**.
5. На iPhone: **Настройки → Основные → VPN и управление устройством** → ваш Apple ID → **Доверять**.
6. **Настройки → Конфиденциальность и безопасность → Режим разработчика** → включить и перезагрузить.

С бесплатным Apple ID приложение работает 7 дней, потом его нужно переустановить тем же способом.

### Android (только AR Room)

1. Скачайте [ARRoom-android.apk](https://github.com/mustafoberdiyev/ar-room/releases/latest/download/ARRoom-android.apk) на телефон.
2. Откройте файл и разрешите установку из неизвестных источников.
3. Нужен Android 10+ и устройство с поддержкой [ARCore](https://developers.google.com/ar/devices) («Сервисы Google Play для AR»).

---

## Структура репозитория

```
ios/        AR Room для iPhone (Swift, SwiftUI, ARKit, RealityKit), подробности — ios/README.md
game/       AR-игра «Кристальный квест» (Swift, SwiftUI, ARKit, RealityKit)
app/        AR Room для Android (Kotlin, Compose, ARCore, SceneView)
scripts/    загрузка и подготовка 3D-моделей (Poly Haven USD → USDZ, Apple USDZ, glTF)
docs/       скриншоты и материалы
.github/workflows/   автоматическая сборка: build-ios.yml, build-game.yml, build-apk.yml, release.yml
```

## Как собирается

Компьютер Mac не нужен: iOS-приложения собираются в **GitHub Actions** на macOS-машине. Проект Xcode генерируется из `project.yml` утилитой [XcodeGen](https://github.com/yonaskolb/XcodeGen), 3D-модели скачиваются и конвертируются скриптами из `scripts/`, готовый `.ipa` публикуется в Releases. Android-версия собирается Gradle на Linux-машине.

Чтобы собрать на своём Mac: `brew install xcodegen`, затем `bash scripts/fetch_usdz.sh`, `python3 scripts/fetch_furniture.py` (нужен `pip install usd-core`), `cd ios && xcodegen generate` и открыть `ARRoom.xcodeproj`.

## Лицензии 3D-моделей

- Poly Haven — [CC0](https://polyhaven.com/license) (общественное достояние)
- Apple AR Quick Look Gallery — демонстрационные модели Apple
- Khronos glTF Sample Assets — по лицензиям, указанным в репозитории Khronos
