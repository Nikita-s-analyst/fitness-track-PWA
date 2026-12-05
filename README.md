# Трекер тренировок (PWA)

Личный трекер тренировок для iPhone. Работает без сервера: данные хранятся на телефоне (IndexedDB), офлайн-режим через service worker.

**Открыть:** https://nikita-s-analyst.github.io/fitness-track-PWA/ → Safari → «Поделиться» → «На экран „Домой“».

## Модель данных
| Таблица | Что хранит |
|---|---|
| `exercises` | справочник упражнений (название, группа, `kind`: weight / reps) |
| `templates` | шаблоны тренировок |
| `templateExercises` | состав шаблона: упражнение, порядок, подходы, диапазон повторов |
| `workouts` | проведённые тренировки (`finishedAt = null` — идёт сейчас), `weekType` под периодизацию |
| `workoutExercises` | упражнения тренировки и их порядок |
| `sets` | подходы: вес, повторы, выполнен |

Экспорт/импорт — все таблицы в одном JSON-файле (вкладка «Ещё»).

## Стек
Vanilla JS (ES-модули), Dexie для IndexedDB, графики — свой SVG. Сборки нет: файлы отдаются GitHub Pages как есть.
При изменении файлов поднимать `VERSION` в `sw.js`.

## Тесты
`tests/e2e.py` — 22 сценария на Playwright (iPhone 14 Pro, чистая IndexedDB на каждый кейс).
```
python3 -m http.server 8765        # из корня репозитория
python3 tests/e2e.py               # анимации выключены
MOTION=no-preference python3 tests/e2e.py   # с анимациями
python3 tests/e2e.py 4 7           # только кейсы 4 и 7
```
