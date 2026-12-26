# CleanMe для Android

Порт iOS-приложения CleanMe на Kotlin и Jetpack Compose. Тексты, картинки, цвета и правила те же.
Общие тексты и картинки берутся прямо из iOS-проекта скриптами из `tools/`, поэтому не расходятся.

## Запуск

Нужны JDK 17 и Android SDK 36. Открыть папку `android/` в Android Studio или:

```bash
./gradlew :app:installDebug
```

| Сборка | Id | Для чего |
|---|---|---|
| `debug` | `ibragim.photocleaner.debug` | разработка, понимает флаги запуска |
| `beta` | `ibragim.photocleaner.beta` | как релиз (R8), но Премиум включён всегда |
| `release` | `ibragim.photocleaner` | Google Play |

Проверки: `./gradlew testDebugUnitTest test :app:lintDebug`.

## Устройство

```
app/            навигация, запуск, манифест: единственный модуль, который видит все экраны
feature/*       по модулю на экран или семью экранов; друг о друге не знают
core/ui         общие составные части: колода свайпа, просмотр, подарок, карточки фото
core/designsystem  цвета, шрифты, кнопки, иконки, вибрация
core/data       правила и состояние: лимиты свайпов, советы, альбомы, статистика, напоминания
core/jobs       долгие задачи: очередь, фоновая служба, полоска прогресса
core/analysis   похожие, мусорные и лучшие фото; всё считается на телефоне
core/compress   сжатие фото и видео, живые фото
core/vault      сейф: шифрование AES-256-GCM, ключ в Android Keystore
core/media      доступ к галерее (MediaStore), корзина
core/premium    RevenueCat, тарифы, расписание пейвола
core/analytics  своя аналитика и Firebase
core/resources  строки и форматы чисел
core/common, core/model  основа без зависимостей
```

Правила:

- `feature` зависит только от `core`. Переход на другой экран идёт через `AppNavigator`.
- Состояние правил (`SwipeQuota`, `SwipeSession`, `SimilarBoard`, `CupMatch`…) неизменяемое: каждое
  действие возвращает новое значение. Поэтому они тестируются без экрана и телефона.
- Время берётся из `AppTime`, настройки из `KeyValueStore`: в тестах их подменяют.
- Удаление только через `Cleaner`: он показывает системное подтверждение и ведёт статистику.
- Настройки сборки живут в `build-logic/`, версии в `gradle/libs.versions.toml`.

Новый экран: модуль `feature/имя` с плагином `cleanme.android.feature`, строка в `settings.gradle.kts`,
маршрут в `Route.kt` и `AppNavHost.kt`.

## Тексты и картинки

```bash
python3 tools/import_strings.py
```

```bash
python3 tools/import_assets.py
```

Первый скрипт читает `Shared/Localizable.xcstrings`. Замены для Android («айфон» → «телефон») и тексты,
которых нет на iOS, лежат в `tools/strings_overrides.json`. Записываются только строки, которые
использует код; чтобы узнать имя новой, запустите с `--all`.

## Флаги запуска (только debug)

```bash
adb shell am start -n ibragim.photocleaner.debug/com.cleanme.app.MainActivity --ez premium true
```

`premium`, `free`, `noLaunchPaywall`, `demoPaywall` (тарифы с придуманными ценами), `giftLaunch`,
`demoLibrary`, `demoRecommendations`, `resetOnboarding`, `onboardingStep` (строка: `photos`, `library`…),
`resetSwipeQuota`, `swipeQuotaUsed` (число), `swipeStreakDay` (число), `compressGiftReady`, `reviewPrompt`.

## Перед релизом

1. **Покупки.** Публичный ключ Google Play из RevenueCat (`goog_…`) в `gradle.properties`,
   `cleanme.revenueCatKey`. Без него пейвол пишет, что покупки недоступны.
2. **Firebase.** `google-services.json` в `app/`. Без него нет Firebase Analytics и удалённых лимитов.
3. **Своя аналитика.** Сервер должен принимать `environment: "googleplay"`, затем вписать адрес в
   `cleanme.analyticsUrl`. Пока поле пустое, релиз ничего не отправляет.
4. **Подпись.** `keystore.properties` рядом с `settings.gradle.kts`: `storeFile`, `storePassword`,
   `keyAlias`, `keyPassword`.
5. **Play Console.** Обосновать доступ ко всем фото и видео и фоновую службу (`mediaProcessing`,
   `dataSync`), заполнить раздел о данных.

## Чем отличается от iOS

- Удалённое попадает в системную корзину на 30 дней, вместо «Недавно удалённых».
- «Живые фото» это Motion Photo от Pixel и Samsung.
- Альбомы живут внутри приложения: Android не даёт складывать чужие файлы в альбомы галереи.
- «Похожие» ищет собственный алгоритм вместо Apple Vision.
- «Поделиться → CleanMe» открывает отдельный экран вместо расширения.
- Сжатие продолжается с закрытым экраном за счёт фоновой службы.
