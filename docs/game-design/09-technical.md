# Технические изменения

**Статус:** черновик на утверждение
**Связано:** [Боевка](03-combat.md), [Прогрессия](05-progression.md), [Уровни](06-levels.md), [Глава II](07-chapter2.md)

---

## 1. Принципы

1. Фундамент не переписывается. Новые системы надстраиваются над `GameFlow`,
   `Level`, `Player`, `SaveGame`.
2. Контент остаётся данными. Новый враг, проп, вода, платформа и гейт — поля
   JSON и карточки, а не ветки в загрузчике.
3. Один таймлайн. Всё геймплейное — в `_physics_process` на 120 Гц.
4. Совместимость. Старые ID, старые сейвы и старые диалоги читаются.
5. Каждая новая система получает headless-тест.

---

## 2. Новые автозагрузки

| Имя | Где | Зачем |
|---|---|---|
| `PGS` | `scripts/systems/progression.gd` | Способности, осколки, сосуды, пометки, имена |
| `MAP` | `scripts/systems/map_data.gd` | Посещённые клетки, иконки, быстрый переход |

Оба регистрируются в `project.godot` в секции `[autoload]` после `SaveGame`,
чтобы порядок инициализации был предсказуем.

`PGS` не хранит сцену. Он только считает производные значения и отдаёт данные
в `Player`, `HUD`, `Overlay`.

```
PGS.has_ability(id) -> bool
PGS.grant_ability(id) -> void
PGS.max_hp() -> int
PGS.max_ink() -> int
PGS.equip_marks(ids) -> bool
PGS.bonus_for(kind, context) -> float
PGS.save_dict() -> Dictionary
PGS.load_dict(data) -> void
```

`MAP` работает с сеткой 32 px на текущий уровень. Он не хранит геометрию,
только посещённые клетки. Геометрия берётся из JSON при открытии карты.

---

## 3. Данные

### 3.1. `EntityStats`

Добавить необязательные поля со значениями по умолчанию:

```
poise: int = 0
ink_reward: int = 0
parryable_melee: bool = true
parryable_projectile: bool = true
armor: int = 0
shield_arc: float = 0.0
contact_damage: bool = true
```

Старые карточки не правятся: значения по умолчанию сохраняют поведение.

### 3.2. `AIProfile.Kind`

Добавить:

```
SHIELDER
DISRUPTOR
DUELIST
BURROWER
TANK
TRAP
```

Поведение остаётся в сценах. `Kind` нужен только для выбора компонента и
валидации. `params` хранит числа конкретной реализации. Новые значения
добавляются **в конец** enum: `CHASER = 1`, `FLYER = 2`, `TURRET = 3`,
`BOSS = 4` уже записаны в карточках и не должны сдвинуться.

### 3.3. `WeaponDef`

Добавить группу «Тяжёлый удар»:

```
heavy_damage: int = 2
heavy_windup: float = 0.10
heavy_active: float = 0.14
heavy_cooldown: float = 0.22
heavy_reach: Vector2 = Vector2(80, 64)
heavy_ink_cost: int = 25
heavy_pierce: int = 0
heavy_marks: bool = false
```

Для пера:

```
ranged: bool = false
projectile_scene: PackedScene
projectile_speed: float = 720.0
ink_cost: int = 6
pierce: int = 1
```

### 3.4. `PropDef`

Сейчас `kind` — строка `"pickup"`, а не enum. Сохраняем строку, чтобы не
переписывать существующие карточки и валидатор. Добавляем значения:

```
"pickup"        — старый осколок души, совместимость
"heart_shard"   — 1/3 сердца
"ink_vessel"    — +25 к максимуму чернил
"mark"          — пометка на полях
"name"          — имя
"weapon"        — оружие в мире
"key"           — сюжетный ключ
```

Новые поля:

```
amount: int = 1
payload: StringName
```

`payload` — ID пометки, имени, оружия или ключа. `is_valid()` обновляется:
разрешены все перечисленные `kind`, `payload` обязателен для `mark`, `name`,
`weapon` и `key`, а `soul_amount` проверяется только для `"pickup"`.
`prop.soul_shard` остаётся для совместимости и читается как старый `"pickup"`
до 0.8. Поле `soul_amount` не переименовываем в этой версии: для `"pickup"`
оно означает количество чернил. Новое имя `ink_amount` можно добавить
алиасом позже, когда старые карточки будут пересобраны.

### 3.5. `LevelData`

Новые секции JSON. Все необязательные, старые уровни грузятся без изменений.

```json
{
  "kind": "story",
  "water": [
    { "id": "cistern", "x": 0, "y": 780, "w": 6000, "h": 180,
      "surface_y": 780, "damage": 1, "slow": 0.8 }
  ],
  "moving_platforms": [
    { "id": "shelf_1", "x": 1500, "y": 860, "w": 192, "h": 32,
      "axis": "y", "range": 192, "period": 4.0, "phase": 0.0 }
  ],
  "hazards": [
    { "id": "letters_1", "kind": "falling_letter", "x": 1800, "w": 1200,
      "interval": 2.5, "telegraph": 0.8, "damage": 1 },
    { "id": "erase_1", "kind": "erasing_floor", "x": 2600, "w": 320,
      "period": 6.0, "telegraph": 0.8 }
  ],
  "light_zones": [
    { "id": "torch_1", "x": 900, "y": 700, "r": 240 }
  ],
  "gravity_zones": [
    { "id": "margin_1", "x": 1800, "y": 0, "w": 1800, "h": 1100, "dir": "up" }
  ],
  "ability_gates": [
    { "id": "ink_curtain_1", "x": 3200, "y": 832, "w": 32, "h": 224,
      "requires": "ability.ink_dash" }
  ],
  "encounters": [
    { "id": "cistern_b", "x": 2200, "w": 1200,
      "waves": [["cistern_sentry_1", "cistern_blotter"]] }
  ],
  "map": { "cell": 32, "hide_until_visited": true }
}
```

Правила:

- `water.surface_y` может меняться скриптом через `Level.set_water_surface(id, y)`.
- `moving_platforms` — кинематические тела, не `TileMapLayer`.
- `hazards.falling_letter` использует тень и таймер, как капля босса.
- `hazards.erasing_floor` убирает участок пола на `period` секунд, оставляя
  телеграф-контур; пол возвращается автоматически.
- `light_zones` — только визуал и маска видимости, не физика.
- `gravity_zones` меняют направление гравитации игрока и врагов, но не камеру.
  В зоне `dir=up` капли и частицы летят вверх, а игрок прыгает от потолка.
  Камера остаётся вертикальной, чтобы не терять управление.
- `ability_gates` — статические тела с проверкой способности.
- `encounters` — необязательные волны. Старые `placements` остаются.
- `map.cell` фиксирован 32, но поле оставлено для будущего.

### 3.6. Диалоги и катсцены

Диалог:

```json
{
  "version": 1,
  "id": "apprentice_meet",
  "condition": "",
  "lines": [
    { "speaker": "dialogue.apprentice.name", "text": "dialogue.apprentice_meet.1" }
  ],
  "grant": "ability.double_jump"
}
```

`condition` — строка вида `flag:archivist_dead`, `ability:ability.ink_dash`,
`names:4`. Пустая строка значит «всегда».

Катсцена:

```json
{
  "version": 1,
  "id": "ch02_intro",
  "slides": [
    { "text": "cutscene.ch02.intro.1", "art": "hall" }
  ]
}
```

Добавить арты: `city`, `hall`, `pen`, `cistern`, `scriptorium`, `vault`,
`margin`, `paper`, `editor`, `tide`. Если арт неизвестен, рисуется `ink` и пишется
предупреждение, а не падение.

### 3.7. Выбор концовки

Отдельный JSON `content/choices/ending.json`:

```json
{
  "version": 1,
  "id": "ending",
  "prompt": "ui.choice.ending.prompt",
  "options": [
    { "id": "write", "label": "ui.choice.write", "cutscene": "ending_write" },
    { "id": "clean", "label": "ui.choice.clean", "cutscene": "ending_clean" },
    { "id": "inscribe", "label": "ui.choice.inscribe", "cutscene": "ending_inscribe",
      "requires": { "names_count": 24, "flag": "apprentice_final_talk" } }
  ]
}
```

---

## 4. Игрок

### 4.1. Поля

```
ink: float
max_ink: float
parry_t: float
parry_window: float
heavy_hold: float
heavy_ready: bool
abilities: Array[StringName]
marks: Array[StringName]
grapple_t: float
ink_walk: bool
absorb_t: float
```

`max_hp` становится функцией от `PGS`, а не константой. `MAX_HP` остаётся
константой базы 5.

### 4.2. Порядок обработки

1. `GameFlow` читает ввод один раз.
2. `Player` обрабатывает урон, смерть, лечение.
3. Атака: удержание → тяжёлый удар; короткое нажатие → парирование/лёгкий.
4. Рывок, прыжок, способности.
5. Движение и `move_and_slide`.

### 4.3. Способности

| Способность | Реализация |
|---|---|
| Двойной прыжок | второй прыжок в воздухе, сброс при касании земли |
| Просвет | флаг рывка, игнорирующий слой `ink_barrier` |
| Строка | состояние `GRAPPLE`, луч к якорям, скорость к точке |
| Гладкая бумага | смена гравитации у чернильной стены, ограничение 6 чернил/с |
| Впитывание | удержание кнопки способности, поглощение снарядов в радиусе, кулдаун 1,5 с; при наличии якоря приоритет у крюка |

### 4.4. Метка

Метка хранится на враге: `marked_t: float`. Игрок только наносит.
Взрыв при смерти считает `Level` или сам враг через сигнал `died`.

---

## 5. Уровень

### 5.1. Загрузка

`Level._load_data()` читает новые секции и создаёт:

- `WaterZone` — Area2D с поверхностью;
- `MovingPlatform` — AnimatableBody2D;
- `Hazard` — узел с таймером;
- `LightZone` — PointLight2D или маска;
- `AbilityGate` — StaticBody2D + проверка;
- `Encounter` — менеджер волн.

Старые секции `solids`, `one_ways`, `doors`, `switches`, `placements`,
`props`, `decor` не меняются.

Волны `encounters` создают врагов с ID `wave_<n>`. Они временные, как
`summon_*`: не попадают в `killed`, но входят в `enemy_count()` и в условие
зачистки комнаты. Если комната не зачищена, при загрузке волна начинается
заново. Это отличается от постоянных `placements`, которые помнятся по ID.

### 5.2. Карта

`Level` при входе в комнату сообщает `MAP.enter_room(level_id, rect)`.
Раз в 0,25 с `MAP` отмечает клетки вокруг игрока. При смерти и загрузке
карта не сбрасывается.

### 5.3. Чекпоинты

Касание чекпоинта:

- лечит до полного;
- пишет автосейв;
- сообщает `MAP` отметить комнату.

### 5.4. Гейты

`AbilityGate` проверяет `PGS.has_ability(required)`. Если способности нет,
показывает подсказку и не пропускает. Валидатор проверяет, что за гейтом
нет обязательного сюжетного пути без альтернативы.

---

## 6. Сохранения v7

### 6.1. Новые поля

```json
{
  "version": 7,
  "ink": 80,
  "abilities": ["ability.double_jump"],
  "shards": 2,
  "vessels": 1,
  "marks_owned": ["mark.blot"],
  "marks_equipped": ["mark.blot"],
  "names": ["name_ch02_apprentice"],
  "chapters_cleared": ["ch01_hall"],
  "map": {
    "ch01_hall": { "w": 440, "h": 23, "cells": "base64" }
  },
  "ending": "",
  "epilogue_seen": false,
  "ng_plus": false
}
```

Правила:

- `soul` больше не пишется, читается как `ink` при миграции.
- `max_hp` не хранится: вычисляется из `shards`.
- `map.cells` — битовая маска посещённых клеток, base64.
- `marks_owned` и `marks_equipped` — разные списки.
- `names` — стабильные ID, дубликаты отбрасываются.
- `ending` — `""`, `write`, `clean`, `inscribe`.
- `epilogue_seen` — эпилог за 24 имени уже показан.
- `ng_plus` — флаг нового прохождения.

### 6.2. Миграция 6 → 7

```
1. ink = clamp(soul, 0, 100)
2. abilities = []
3. shards = 0
4. vessels = 0
5. marks_owned = []
6. marks_equipped = []
7. names = []
8. chapters_cleared = [level] если cleared и level не пуст
9. map = {}
10. ending = ""
11. epilogue_seen = false
12. ng_plus = false
13. hp = min(hp, 5)
14. version = 7
```

Старые ключи `soul`, `killed`, `triggers`, `props`, `switches`, `rooms`
сохраняются. Неизвестные ключи не удаляются.

### 6.3. Размер

- Один слот не больше 64 КБ.
- Карта сжимается битовой маской, не списком клеток.
- История карт хранится только для посещённых страниц.
- Чернильные следы остаются ограниченными 1024 отметками.

---

## 7. Интерфейс

### 7.1. HUD

- Сердца: до 8.
- Чернильница: 0–175, волна, деления по 25.
- Оружие и 3 пометки.
- Полоса босса: HP, фаза, печать.
- Индикатор парирования только в обучении.

### 7.2. Overlay

Добавить состояния:

```
MAP
LOADOUT
CHAPTER_END
CHOICE
```

- `MAP`: рисует карту текущей страницы, масштаб, перемещение.
- `LOADOUT`: оружие, пометки, описание. Доступен в хабе и у чекпоинта,
  чтобы нельзя было менять билд посреди боя.
- `CHAPTER_END`: итоги, имена, время, кнопка «В хаб» и «Дальше».
- `CHOICE`: три варианта, условие третьего.

### 7.3. Титул

- «Играть»: новая история, продолжить, главы.
- «Главы»: список открытых страниц.
- «Сохранения», «Настройки», «Выход».
- На титуле показывать текущую главу и собранные имена.

---

## 8. Валидация

Добавить в `tools/validate_content.gd`:

- у каждого имени уникальный ID, всего 24;
- у каждой пометки уникальный ID, всего 12;
- осколков в мире 8 + 1 награда, сосудов 2 + 1;
- каждая страница имеет 3 имени;
- каждый набор имён встречается 4 раза;
- все `ability_gates` ссылаются на существующую способность;
- все `conditions` ссылаются на существующие флаги/способности;
- все `choices` ведут на существующие катсцены;
- все `art` в катсценах входят в известный список;
- все диалоги и катсцены имеют ключи в обеих локалях;
- у воды есть безопасная платформа выше поверхности;
- у арены босса ширина не меньше 1600;
- у страницы есть 3 чекпоинта;
- цепочка `next_chapter` не имеет циклов и ведёт к финалу.

Валидатор возвращает `1` при ошибке и печатает путь к файлу.

---

## 9. Тесты

| Тест | Что проверяет |
|---|---|
| `tests/combat_ink.tscn` | Начисление, трата, разлив, HUD |
| `tests/parry.tscn` | Окно, успех, провал, снаряд, босс |
| `tests/heavy.tscn` | Стоимость, броня, щит, метка |
| `tests/enemies.tscn` | Каждый враг делает свою роль |
| `tests/abilities.tscn` | 5 способностей и их гейты |
| `tests/progression.tscn` | Осколки, сосуды, пометки, имена |
| `tests/map.tscn` | Посещённые клетки, туман, иконки |
| `tests/save_v7.tscn` | Миграция v6, чтение, запись, размер |
| `tests/ch02.tscn` | Вся глава II от входа до финала |
| `tests/hub.tscn` | Хаб, стена, верстак, врата |
| `tests/endings.tscn` | Три концовки и условие истинной |
| `tests/balance.tscn` | Обновить под новую экономику |
| `tests/smoke.tscn` | Обновить число врагов и чекпоинтов |
| `tests/traverse.tscn` | Обновить под новые страницы |
| `tests/content_pipeline.tscn` | Новые карточки и манифест |

Все тесты запускаются headless с отдельным `APPDATA`, как сейчас.

---

## 10. Производительность

| Система | Бюджет |
|---|---|
| Частицы | 240 на экран, 120 на Android |
| Свет | 4 активных источника, остальные запечены |
| Вода | 1 слой, без тяжёлого шейдера |
| Карта | Рисуется один раз, кэш на комнату |
| Сохранение | Не чаще 1 раза на физический тик, в фоне |
| Память | Не больше 60 МБ в бою с боссом |
| Draw calls | Не больше 70 в худшем кадре |

Правила:

- Новые эффекты не добавляются без бюджета.
- Мобильная сборка проверяется на реальном устройстве после 0.7 и 0.9.
- Карта не перерисовывается каждый кадр.
- Свет в Хранилище не должен включать тени на всех объектах.

---

## 11. Файлы

### Новые

```
scripts/systems/progression.gd
scripts/systems/map_data.gd
scripts/world/water_zone.gd
scripts/world/moving_platform.gd
scripts/world/ability_gate.gd
scripts/world/gravity_zone.gd
scripts/world/hazard.gd
scripts/world/encounter.gd
scripts/actors/warden.gd
scripts/actors/vault.gd
scripts/actors/binder.gd
scripts/actors/editor.gd
scripts/actors/golem.gd
scripts/actors/blotter.gd
scripts/actors/smudge.gd
scripts/actors/renegade.gd
scripts/actors/worm.gd
scripts/ui/map_screen.gd
scripts/ui/loadout_screen.gd
scripts/ui/chapter_end.gd
scripts/ui/choice_screen.gd
content/props/pickup_heart_shard.tres
content/props/pickup_ink_vessel.tres
content/props/pickup_mark.tres
content/props/pickup_name.tres
content/props/pickup_weapon.tres
content/props/pickup_key.tres
content/entities/enemy_blotter.tres
content/entities/enemy_smudge.tres
content/entities/enemy_renegade.tres
content/entities/enemy_worm.tres
content/entities/enemy_golem.tres
content/entities/enemy_puddle.tres
content/entities/boss_warden.tres
content/entities/boss_vault.tres
content/entities/boss_binder.tres
content/entities/boss_editor.tres
content/weapons/quill.tres
content/choices/ending.json
```

### Изменяемые

```
scripts/actors/player.gd
scripts/actors/keeper.gd
scripts/world/level.gd
scripts/core/game_flow.gd
scripts/systems/save_game.gd
scripts/ui/hud.gd
scripts/ui/overlay.gd
scripts/ui/title.gd
scripts/ui/dialogue.gd
scripts/ui/cutscene.gd
scripts/content/entity_stats.gd
scripts/content/ai_profile.gd
scripts/content/weapon_def.gd
scripts/content/prop_def.gd
scripts/content/level_data.gd
scripts/content/prop_database.gd
scripts/content/level_draft.gd
scripts/content/level_package.gd
scripts/ui/level_editor.gd
scripts/ui/level_editor_canvas.gd
tools/validate_content.gd
tools/build_manifest.gd
content/levels/index.json
content/manifest.json
docs/content-schema.md
docs/saves.md
```

---

## 12. Порядок внедрения

1. `PGS` и fields без контента.
2. Сохранение v7 и миграция.
3. Чернильница и парирование.
4. Новые враги и элиты.
5. Способности и гейты.
6. Вода, платформы, опасности, свет.
7. Карта и хаб.
8. Имена, осколки, сосуды, пометки.
9. Экран выбора и концовки.
10. Валидатор, тесты, сборки.

Каждый шаг заканчивается зелёными тестами и сборкой. Нельзя начинать
следующий шаг с красными тестами.

---

## 13. Риски

| Риск | Решение |
|---|---|
| Вода и физика 120 Гц расходятся | Вода только замедляет и наносит урон, не меняет гравитацию |
| Парирование на сенсоре | Окно 0,20 в «Истории», отдельная подсказка, тест на устройстве |
| Миграция ломает сейвы | Тест v6→v7, бэкап, чтение старых ключей |
| Карта раздувает сейв | Битовая маска, лимит 64 КБ, тест размера |
| Свет тормозит Android | Запечённые зоны, не больше 4 источников |
| Новые гейты запирают игрока | Валидатор проверяет альтернативный путь назад |
| Манифест расходится с файлами | `build_manifest` в CI и перед экспортом |

---

## 14. Редактор уровней

Новые поля не должны остаться доступными только руками в JSON. Иначе
редактор начнёт терять данные при сохранении.

### 14.1. Что добавить в редактор

| Версия | Что |
|---|---|
| 0.7 | Вода и её поверхность, рычаги-клапаны, движущиеся полки, падающие буквы |
| 0.8 | Пропы имён, осколков, сосудов и пометок; гейты способностей; карта |
| 0.9 | Опасности, гравитационные зоны, стирание пола, лучи |

### 14.2. Правила

- `LevelDraft` сохраняет **все** секции, включая неизвестные. Сейчас это
  главный риск потери данных.
- Новые объекты получают стабильные ID при создании, а не при сохранении.
- Инспектор показывает `requires`, `payload`, `surface_y`, `dir` и другие
  поля с подсказками.
- Валидация в редакторе повторяет `validate_content.gd`, но не блокирует
  черновик: ошибки показываются в панели.
- Тестовый запуск карты учитывает выданные способности и стартовый инвентарь.
- Импорт и экспорт пакетов карт сохраняют новые секции.

### 14.3. Приоритет

Если время ограничено, сначала поддержать то, без чего нельзя собирать
контент:

1. Пропы имён, осколков, сосудов и пометок.
2. Гейты способностей и вода.
3. Опасности и гравитация.
4. Полная карта и предпросмотр.

Ручное редактирование JSON остаётся допустимым, но только для отладки. Если
уровень нельзя собрать в редакторе, конвейер сломан.
