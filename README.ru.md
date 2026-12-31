<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
Форк <a href="https://github.com/fxgl/steamac">steamac</a>: лёгкая VM на Apple Silicon, которая загружает
минимальный Debian trixie и запускает ARM64-клиент Steam от Valve сразу в Steam Big Picture под DRM-сеансом <code>gamescope</code>.
Графический драйвер хоста: только KosmicKrisp (Metal 4).
</p>

<p align="center">
<a href="manual/README.md">Manual (English)</a> · <a href="manual/ja/README.md">マニュアル (日本語)</a>
</p>

## Отличия от upstream

- **Только KosmicKrisp**: MoltenVK удалён. Требуется **macOS 27 или новее** на Apple silicon.
- **Гостевая ОС Debian, только Big Picture**: Debian trixie minimal в одном GPT-диске из rootfs + home (ext4).
  Нет Desktop Mode, Plasma, A/B-слотов и initramfs. DRM-сеанс `gamescope` (3.16.22 из contrib `trixie-backports`)
  запускает Steam Big Picture с интеграцией `--steam`; SteamOS загружается только после нажатия **Запустить SteamOS** в
  стартовом окне лаунчера. Старый сеанс `sway` остаётся доступным при `steamac.session=sway`.
- **DXMT по умолчанию**: Windows-игры используют DXMT (D3D11/10 напрямую в Metal), если профиль игры не выбирает
  Vulkan. Исполнитель хоста — `wmtr` (`libwmtr_host.dylib`); DXMT включён как гостевая нагрузка.
- **Лёгкий хост и ядро**: удалены отчёты о сбоях (Sentry), отчёты о проблемах, стриминг Moonlight, GPTK, игровая
  статистика и Sparkle/автообновление. Гостевое ядро — минимизированная сборка 7.2.9 с `CONFIG_MODULES=n` и без
  драйверов и ФС, нужных только Frame/SteamOS.
- **Современный путь вывода изображения**: двойная буферизация загрузки scanout вне главного потока,
  пропуск загрузки scanout, пока её закрывает непрозрачный слой DXMT-игры, MetalFX super resolution и
  2× frame generation, render scale (25–100%), хостовые ограничения FPS DXMT (передний/фоновый/скрытый режим),
  а также настройки более высокой частоты обновления и времени выполнения.
- **Интеграция с гостем**: часовой пояс Mac и 12/24-часовой формат времени всегда передаются гостю; ссылки http(s),
  открытые внутри SteamOS, передаются в браузер Mac по умолчанию.
- **Помощники совместимости**:
  - GPU identity для игры (`STEAMAC_GPU_VENDOR=amd|nvidia`, патч Mesa Venus) и отключение микрофона для игры;
  - лаунчер DOOM Eternal и хуки `steam-title-defaults`;
  - настройка zram swap (по умолчанию 0) с LZ4 в ядре, плюс sysctl/THP-тюнинг;
  - помощник EAC/FEX-EAC (`steam-fex-eac`, `eac-launch`, скрипты сборки `fex-eac/`) и Experimental game support;
  - установщик GE-Proton `steamac-ge-proton` в госте.
- **Гостевые компоненты скачиваются с GitHub**: `Image`, `debian-rootfs.img` и `gvproxy` не входят в приложение/DMG.
  Приложение загружает их из GitHub Releases этого форка (с проверкой SHA-256) в
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`. `debian-rootfs.img` скачивается только для
  установки/пересоздания образа и удаляется после создания/обновления диска.

## Требования

- Mac на Apple silicon с macOS 27 или новее.
- Аккаунт Steam.
- Для сборки из исходников: Xcode, Homebrew, Rust, Docker или Apple `container` (сборка гостевого образа).

## Вспомогательные команды (внутри гостя Debian)

- `steamac-ge-proton` — скачать и установить последний GE-Proton в `compatibilitytools.d` Steam.
- `/usr/lib/steamac/steam-fex-eac status` / `/usr/lib/steamac/steam-fex-eac` — подготовить или проверить среду EAC/FEX-EAC
  при включённой **Settings → Advanced → Experimental game support**. Для сборки FEX в госте нужны `clang`, `cmake`, `ninja-build`, `lld` и `git`
  (включены в rootfs).
- `steam-title-defaults`, `steam-dxmt-tool`, `steam-compat-default`, `steam-gfx-path`, `steam-profiles-wait` запускаются
  автоматически перед запуском Steam.

## Документация

- [Руководство](manual/ru/README.md) ([日本語](manual/ja/README.md))
- [Сборка из исходников](manual/ru/building.md)
- [Настройки](manual/ru/settings.md)
- [Как это устроено](manual/ru/architecture.md)
- [Статус и ограничения](manual/ru/status.md)

## Благодарности и лицензия

Форк FX Steam Launcher (Apache-2.0, © 2026 FX GAMES FZ LLC). Части гостевых помощников и патчей Mesa
адаптированы из публичных форков StonkGuy/steamac, r-fallingstar/steamac-lite и Ralsei-x64/Stella; см. `NOTICE`,
`LICENSE` и `manual/architecture.md`.
Steam, SteamOS, Steam Deck и Steam Frame — товарные знаки Valve Corporation. Проект не связан с Valve и не одобрен ею.
