# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Wild Crew: Expedition — кооперативна гра (до 6 гравців) про знімальну команду в експедиції. Godot 4.7.2, GDScript, Jolt Physics, Forward+ на D3D12. Тексти інтерфейсу й документація — українською. Детальна архітектура, формат модів і опис перевірок: `docs/architecture.md`.

## Команди

Godot не в репозиторії: `setup.cmd` (→ `tools/setup.ps1`) завантажує офіційний реліз у `tools/godot/` (у `.gitignore`) і двічі запускає `--import` — перший прохід реєструє класи скриптів, другий імпортує ресурси, яким вони потрібні. Після появи нових `class_name` або ресурсів знову запустіть імпорт:

```
tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
```

Гра: `play.cmd` (GUI-бінарник `Godot_v4.7.2-stable_win64.exe --path .`).

Збірки, лінтера чи тест-раннера немає. Кожен тест — окрема сцена в `tests/`, яка завершується `get_tree().quit(1)` при провалі, тож результат — код виходу процесу. Тести пишуть у `user://` (збереження команди, моди), тому кожному процесу задавайте окрему тимчасову `APPDATA`:

```
APPDATA=<tmp> tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/route_test.tscn
```

- Однопроцесні: `content_test`, `wardrobe_test`, `expedition_grip_test`, `route_test` (`-- --seed=N` змінює seed маршруту).
- Мережеві `team_session_test` (порт 24739) і `route_session_test` потребують двох процесів з різною `APPDATA`: спершу хост без аргументів, через кілька секунд клієнт з `-- --client`. Обидва мають вийти з кодом 0.

Моделі персонажів: правити `art/characters/man{1,3,4,5}_hats.blend`, потім `tools/export_characters.cmd` — експортує в `assets/characters/man*.glb` через `tools/blender/export_glb.py` і перезапускає імпорт. Шлях до Blender береться зі змінної `BLENDER` або зі стандартних місць Steam/Program Files. Інші скрипти в `tools/blender/` — одноразові проходи над `.blend` (риг, одяг, капелюхи), запускаються як `blender -b file.blend -P script.py`.

## Архітектура

Автозавантаження (`project.godot`), у порядку ініціалізації: `Content` (`src/content/catalog.gd`), `Profile`, `Sfx`, `Net`, `Game`. Головна сцена `src/main.tscn` → `src/core/main.gd` перемикає екрани (меню → командний екран → експедиція) і запускає `RouteJourney` на всіх пірах через RPC з seed хоста.

**Хост-авторитетний стан команди.** Клієнт ніколи не змінює стан сам: `Game.request(command, args)` іде RPC на хост → `TeamRules.apply()` над глибокою копією стану → `JsonStore.write()` (атомарна заміна через тимчасовий файл) → тільки після успішного запису стан приймається й повний знімок розсилається всім. Нова дія над станом команди = нова гілка в `TeamRules.apply`, а не прямий запис у `Game.state`. Збереження має `schema_version`; `TeamRules.restore()` мігрує старі файли, новішу версію гра відмовляється перезаписувати.

**Сумісність сесії.** `Net` при реєстрації клієнта порівнює `PROTOCOL_VERSION` (зараз 5) і `Content.fingerprint()`. Відбиток охоплює всі визначення контенту й SHA-256 GLB модів, тож будь-яка зміна вбудованих `src/data/*_db.gd` або набору модів робить хост і клієнт несумісними. Змінюючи мережевий формат RPC, піднімайте `PROTOCOL_VERSION`.

**Контент і моди.** `src/data/*_db.gd` містять вбудовані визначення (предмети, контракти, косметика, озвучка). `Content` зливає їх із паками `user://mods/<id>/manifest.json`: записи модів успадковують вбудований шаблон через `base` і можуть перевизначати лише поля з `OVERRIDES`; ID модів мають namespace `pack:id`. Вбудовані ID стабільні — на них посилаються збереження. Помилка в одному записі відхиляє весь пак.

**Експедиція (`src/route/`).** `RoutePlan` детерміновано за seed будує рельєф, 10 тем сегментів і перешкоди (`route_test` перевіряє детермінізм, шви рельєфу й ухил дороги для seed −64..63). `RouteTerrain` підвантажує колізії й рослинність блоками. `RouteJourney` — центральний вузол: місця в джипі, табори, нокаути, переноска предметів і синхронізація; ввід клієнта йде через `_receive_action`, хост виконує `command()`. Хост симулює джип (`RouteVehicle`) і ragdoll-тіла (`RouteRagdoll`), клієнти отримують пози окремими знімками.

**Персонажі.** `PlayerModel` будує персонажа з GLB за визначенням косметики, веде процедурну анімацію й після неї застосовує IK-хват з `ExpeditionGrip`. Імена кісток мають збігатися з ригом у `.blend` — від них залежать і анімація, і моди тіл.

`archive/prototype` (під `.gdignore`) — стара мапа, тварини, 3D-лобі, реплеї. Godot його не завантажує; це довідка, не активний код.

## Конвенції

- GDScript з табами й явною типізацією; `.gd`, `.tscn`, `.gdshader` — LF (`.gitattributes`), `.cmd`/`.ps1` — CRLF.
- Комітьте `.uid`-файли, які Godot генерує поруч із новими скриптами й шейдерами.
