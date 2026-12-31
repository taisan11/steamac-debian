# Использование лаунчера

[English](../using.md) · **Русский** · [简体中文](../zh/using.md) · [日本語](../ja/using.md)

← [Руководство](README.md)

## FX Steam Launcher.app

`host/launcher/build.sh` (или `./build.sh host`) собирает `work/out/FX Steam Launcher.app` и
`work/out/steamac-vm`. В состав приложения входят `libkrun`, `libvirglrenderer`, `libvulkan_kosmickrisp`,
`libepoxy`, `libwmtr_host` / хранилище шейдеров (когда собрано), а также `libsteamac_voucher_guard.dylib`,
лицензии, значки и скомпилированные локализации. Гостевые компоненты (`Image`, `debian-rootfs.img`, `gvproxy`) **не входят в сборку**:
приложение скачивает их из GitHub Releases форка с проверкой SHA-256 в
`~/Library/Application Support/es.fxgam.steamac/guest-assets` (образ rootfs скачивается только при
создании или пересоздании диска).

Приложение подписано ad-hoc в релизах CI (или единственной идентичностью Developer ID Application,
найденной в связке ключей, при локальной сборке). Его можно переместить в `/Applications`.

При запуске приложение открывает небольшое окно с кнопкой **Запустить SteamOS**: SteamOS загружается только
после нажатия. В окне также есть **Настройки…** и **Завершить FX Steam Launcher**. При запуске без диска
помощник настройки предлагает **Create New Disk…** или **Use an Existing Disk**.
Диск — разреженный GPT-образ с p1 `rootfs` (ext4, минимальный Debian trixie) и p2 `home` (ext4,
расширяется при первой загрузке). Настройки → Дополнительно показывают текущий образ, позволяют создать,
расширить, сжать или освободить место и содержат **Update rootfs…** (пересоздаёт p1 из rootfs последнего
релиза, сохраняя `/home`; ВМ выключается, образ обновляется, и ВМ перезапускается). Удаление образа диска
и приложения удаляет всё; форк не изменяет таблицу разделов Mac.

Диагностика: консоль гостя и журнал лаунчера находятся в
`~/Library/Logs/es.fxgam.steamac/steamac-vm.log`; SIGUSR1 сохраняет текущий кадр.

Запросы браузера внутри SteamOS (`xdg-open` / `steamac-open-url` для ссылок http/https) передаются через
`fx.url` на Mac и открываются в браузере по умолчанию.

## Вспомогательные команды гостя (через SSH или консоль гостя)

- `steamac-ge-proton` — скачать последний релиз GE-Proton с GitHub и распаковать его в
  `~/.local/share/Steam/compatibilitytools.d`.
- `/usr/lib/steamac/steam-fex-eac status` — показать состояние среды EAC/FEX-EAC; при включённой **Experimental game
  support** лаунчер подготавливает пропатченную среду FEX с помощью скриптов `fex-eac/` в
  `/usr/lib/steamac/fex-eac` (инструменты сборки гостя `clang`, `cmake`, `ninja-build`, `lld`, `git`
  включены). Установите Proton Experimental и Proton EasyAntiCheat Runtime в Steam перед включением.
- `steam-title-defaults` выводит/обрабатывает параметры запуска игр (`Dragon's Dogma 2`, `PRAGMATA`,
  `DOOM Eternal`) и вспомогательные настройки идентичности GPU/микрофона для игры.

## Клиент Steam

Выберите клиент в Настройки → Дополнительно → Клиент Steam (применяется при следующем запуске) или с
помощью `--steam-client frame|deck|deckbeta`. Лаунчер передаёт `steamac.steam_client=…` в командной строке
ядра; `/usr/local/bin/steamac-steam` выбирает ветку (`steamdeck_stable`, `steamdeck_publicbeta` или Frame
с `-deckard`) и запускает ARM64-клиент Steam от Valve. **Steam Deck client** (`deck`) используется по
умолчанию.

- **Steam Deck client** (`deck`): публичный ARM64-клиент Deck на `steamdeck_stable`.
- **Steam Deck client (beta)** (`deckbeta`): `steamdeck_publicbeta`.
- **Steam Frame client** (`frame`): бета Frame с `-deckard -steamos3 -gamepadui`.

Bootstrap (`steamac-steam-bootstrap`) при первом запуске скачивает манифест выбранного клиента напрямую
(кэшируется для каждого клиента в `~/.cache/steamac-client-<client>.zip`) и проверяет его SHA-256.
Переключение клиентов позже скачивает другой клиент внутри Steam (прогресс показывается в оверлее
загрузки). В госте Debian Steam запускается пользовательским юнитом systemd `steam.service` (по умолчанию
внутри `gamescope-session.target`; старый запасной `sway` включается через `steamac.session=sway`).
`steamac-steam` выполняет те же хуки
(`steam-profiles-wait`, `steam-share-library`, `steam-fex-eac`, `steam-gfx-path`, `steam-shader-defaults`,
`steam-idle-screensaver`, `mac-clock-format`, `steam-title-defaults`) перед запуском Steam.

## Вход

Экран входа VR клиента Frame не используется в 2D-ВМ. Если аккаунт не запомнен (в
`config/loginusers.vdf` нет `AllowAutoLogin "1"`), лаунчер выбирает публичный клиент Deck
(`steamdeck_stable`) для входа по QR-коду/паролю на экране; после входа с «Remember me» следующий
запуск возвращается к выбранному клиенту. Без доступа к `client-update.steamstatic.com` режим входа
возвращается к выбранному клиенту.

Строки `RecvMsgClientLogOnResponse() : 'Try another CM'` в `connection_log.txt` во время входа — это
обычные переподключения к CM до входа в аккаунт.

## Языки

Лаунчер следует языку macOS (английский, русский, упрощённый китайский; японский каталог включён в этот
форк); журналы и вывод CLI остаются на английском. Каталоги строк находятся в
`host/launcher/Localizable.xcstrings` и `InfoPlist.xcstrings`; `host/launcher/l10n.py` синхронизирует,
проверяет и компилирует их (`check --strict` для релизов, `export`/`import` для переводчиков).
