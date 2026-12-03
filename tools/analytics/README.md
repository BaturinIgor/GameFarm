# Статистика Harvest Hollow (Google Analytics for Firebase)

Схема как в Hearthmend и ZenHab, только для Godot-версии. Работает **только в версии из App Store**:
в TestFlight, при установке из Xcode, в IPA для SideStore, на Android и в тестах ничего не уходит.

## Как устроено

- `godot/scripts/core/analytics.gd` (`Analytics`): какие события уходят и с какими параметрами. Подключён из
  `Game._ready`, `Store` (покупки), `Ads` (реклама), `Hud.open_window` (экраны), выключатель - в настройках
  (`Settings.analytics()`, виден только там, где статистика работает).
- `godot_plugin/` - плагин Godot для iOS, синглтон `HHAnalytics`. Firebase вызывает через рантайм Objective-C,
  без заголовков SDK. Собирается вместе с InAppStore: `tools/build_inappstore.sh <inappstore> <hh_analytics>`.
- `install_firebase.sh` - статические фреймворки Firebase из `Firebase.zip` (версия и SHA в скрипте), манифесты
  приватности (`*_Privacy.bundle`) и `analytics.gdip` в `godot/ios/plugins/analytics`. Без IDFA
  (`GoogleAppMeasurementIdentitySupport` не ставится), IDFV и рекламные сигналы выключены в `[plist]` gdip.
  Firebase 13 требует iOS 15, поэтому в пресете iOS `min_ios_version = 15.0`.
- Тестовые сборки отсекаются дважды:
  1. `GoogleService-Info.plist` кладётся только в сборку для App Store (`ios-godot.yml` с `appstore = true`, `WITH_CONFIG=1`).
     Без него плагин не настраивает Firebase.
  2. Плагин не настраивает Firebase, если чек из песочницы (`sandboxReceipt`: TestFlight и Xcode) или чека нет (SideStore).
- Firebase сам ничего не собирает (`FIREBASE_ANALYTICS_COLLECTION_ENABLED = false`), сбор включает `Analytics.setup`,
  если игрок не выключил статистику. Выключение в настройках стирает данные установки (`resetAnalyticsData`).

## Что уходит

| Событие | Когда |
|---|---|
| `app_installed` (`is_update`) | первый запуск версии со статистикой; `is_update = 1`, если прогресс уже был |
| `tutorial_complete` | первое касание джойстика (обучение пройдено) |
| `level_up` (`level`) | новый уровень, по событию на каждый |
| `location_unlocked` (`location`, `locations`) | открыта новая локация |
| `building_upgraded` (`building`, `building_level`) | построено или улучшено здание усадьбы |
| `house_floor_built` (`floor`) | построен этаж дома |
| `tool_upgraded` (`tool`, `tier`) | улучшен инструмент |
| `talent_learned` (`talent`) | изучен талант |
| `animal_tamed` (`animal`) / `egg_hatched` (`animal`, `rarity`) | новый зверь |
| `dungeon_floor_cleared` (`dungeon`, `floor`) | пройден этаж подземелья |
| `story_chapter` (`resident`, `chapter`) | глава истории жителя |
| `raid_finished` (`win`) | итог набега |
| `daily_goal_claimed` | награда за цель дня |
| `chest_opened` (`chest`, `rarity`) | открыт сундук |
| `purchase_started` / `purchase_completed` / `purchase_failed` (`purchase_product_id`) | покупка за деньги; отмена приходит как `purchase_failed` |
| `in_app_purchase` | Firebase пишет сам по покупкам StoreKit: доход в отчётах GA4 |
| `ad_shown` / `ad_rewarded` / `ad_not_ready` / `ad_failed` | реклама за награду |
| `screen_view` (`screen_name`: раздел навигации или имя окна, `World` - мир) | показ экрана |
| `daily_state` | раз в день: уровень, лучший уровень, монеты, кристаллы, локация, число локаций, сборы, заработано монет, звери, Pro, покупки, дней с первого запуска |
| user properties `build_type` (всегда `appstore`), `first_seen_week` (понедельник недели первого запуска), `level`, `is_pro`, `is_payer` | для разрезов и когорт; DevDash берёт только `build_type = appstore` |

У игровых событий есть уровень героя (`level`), у всех - экран (`screen`). Частые действия (сбор, бой, продажа)
по одному не уходят, только счётчиками в `daily_state`.

## Включение (владелец)

1. Приложение в Firebase заведено (iOS, bundle ID `com.personal.gamefarm`), файл - `tools/analytics/GoogleService-Info.plist` (в .gitignore).
2. Секрет GitHub: `gh secret set GOOGLE_SERVICE_INFO_PLIST < tools/analytics/GoogleService-Info.plist`.
3. Сборка для App Store: Actions → «Build IPA (Godot)» → Run workflow с галкой «Подписать и загрузить». В логе шага
   Install Analytics должно быть «Firebase Analytics подключён».
4. GA4 → Администратор → «Специальные определения»: user properties `level`, `is_payer`, `is_pro`, `first_seen_week`,
   параметры событий `location`, `building`, `tool`, `purchase_product_id`, `screen`. Без этого их не видно в отчётах.
5. App Store Connect → App Privacy, добавить к тому, что уже указано для AdMob:
   - **Usage Data → Product Interaction**: Analytics, не связано с личностью, не для отслеживания;
   - **Identifiers → Device ID**: Analytics (ID установки Firebase), не связано с личностью, не для отслеживания;
   - **Purchases → Purchase History**: Analytics, не связано с личностью, не для отслеживания.
6. Политика конфиденциальности (`privacy.html` и `docs/privacy.html`) уже описывает статистику.

## Проверка

В тестах (`godot/tests/test_analytics.gd`) события ловит `Analytics.sink`. Из TestFlight события не уходят
намеренно, поэтому первая проверка вживую - после выхода в App Store: GA4 → «Отчёты в реальном времени».
