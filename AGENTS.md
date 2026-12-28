# HWStats
- Проверка: `swift test`, затем `scripts/build-app.sh`. Показатели в терминале: `swift run hwprobe [--loop]`.
- Без сторонних зависимостей, только macOS 27+ и Apple Silicon. Интерфейс на английском и русском.
- Ключи строк — английские, русский перевод в `Resources/Localizable.xcstrings`; сверку делает `scripts/check-strings.sh`.
  Помощник передаёт не текст, а `HelperMessage`: слова подбирает приложение.
- Запись в SMC только в `HWStatsHelper`. Любой новый режим вентиляторов должен проходить через `FanGuard`.
- Решения и изменения плана записывать в `docs/PLAN.md`. Коммиты частые и небольшие.
