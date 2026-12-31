# Как это устроено

[English](../architecture.md) · **Русский** · [简体中文](../zh/architecture.md) · [日本語](../ja/architecture.md)

← [Руководство](README.md)

`steamac-debian` загружает минимальный гость Debian trixie на Apple Silicon и запускает ARM64-клиент
Steam от Valve напрямую в Steam Big Picture под DRM-сеансом `gamescope`. SteamOS загружается только после
нажатия **Запустить SteamOS** в стартовом окне лаунчера. Хосту требуется macOS 27 или новее; в качестве
единственного хостового драйвера Vulkan используется KosmicKrisp (Metal 4). DXMT — путь по умолчанию
для Windows-игр.

| Каталог | Что внутри |
|---|---|
| `host/kosmickrisp/` | KosmicKrisp (Mesa 26.3.2 @ `959338a` плюс патчи), собран без LLVM во время работы, `-Db_ndebug=true`; только macOS 26+ / 27+ |
| `host/libepoxy/` | libepoxy 1.5.10, собран из закреплённых исходников для macOS 15.0 |
| `host/virglrenderer/` | virglrenderer с Venus, blob scanout, общей памятью и патчами интеграции KosmicKrisp; открывает драйвер Vulkan во время работы (`VKR_VULKAN_DRIVER`) |
| `host/libkrun/` | libkrun v2.0.0 и rutabaga_gfx с патчами SteamAC (гостевая память macOS, blob scanout, изменение размера дисплея, CoreAudio, пауза/возобновление, wmtr) |
| `host/dxmt/`, `wmtr/` | Закреплённый DXMT + патчи, статический LLVM 15, airconv, полезные нагрузки x86-64 и ARM64EC; `wmtr` — слой ремотинга winemetal (`libwmtr_host.dylib` внутри процесса ВМ, гостевой `winemetal.so` через virtio-gpu) |
| `host/shader-store/` | Вспомогательная утилита дискового кэша шейдеров для хостового графического стека |
| `host/launcher/` | `steamac-vm` (Swift/AppKit): стартовое окно, окно Metal, суперразрешение MetalFX, опциональная генерация кадров, масштаб рендеринга, ограничение кадров DXMT, оверлей загрузки/выключения, ввод/контроллеры (проброс uinput/HID), звук, буфер обмена, перенаправление ссылок в браузер, общая папка, сеть, SSH, приостановка, настройки |
| `host/vrhost/` | Только `include/vrlink.h` (заголовок интерфейса). Реализация VR-хоста пока не входит в этот форк. |
| `guest/kernel/` | Linux 7.2.9, всё встроено (`CONFIG_MODULES=n`), 4K-страницы, Apple TSO для FEX, uinput/hidraw/hid-playstation, исправления virtio-snd, адаптивное активное ожидание в простое; конфигурация в `config/` и сгенерированный `config-steamac` |
| `guest/debian/` | Минимальный оверлей Debian trixie: DRM-сеанс `gamescope` (`gamescope-session`, `gamescope-onready`, `gamescope-cleanup`, PNG-курсоры и ресурсы в `/usr/share/steamac`) плюс запасной вариант со старым `sway` + Xwayland, автологин, `steamac-session`, `steamac-steam`, `steamac-steam-bootstrap`, `steamac-prepare-home`, `steamac-mount-share`, `steamac-swap`, `steamac-open-url`/`xdg-open` (перенаправление ссылок в браузер), юниты networkd/SSH/swap/share, правило PipeWire для микрофона, настройка sysctl/THP, `steamac-ge-proton` |
| `guest/layer/` | Гостевые вспомогательные скрипты и юниты, вшитые в корневую файловую систему Debian: хуки `steam-*`, `steam-title-defaults`, `steam-fex-eac`, `eac-launch`, `fex-eac/`, `doom-eternal`, `audio-layout`, `mac-clock-format`, пользовательские юниты `steam.service` / `gamescope-session`, юниты агента прогресса |
| `guest/mesa/` | ICD Mesa Venus/zink для aarch64 и x86_64/i386; локальные патчи Venus/zink в `patches/` (0003–0010) |
| `guest/progress-agent/` | Rust `fx-progress-agent`: протокол прогресса/сеанса `fx.progress`, буфер обмена, HID геймпада, сон/пробуждение, синхронизация часов, освобождение памяти |
| `guest/vr/` | Только `include/steamac_vr_guest.h` (заголовок интерфейса); среда выполнения VR пока не включена. |
| `scripts/debian/` | Собирает корневую файловую систему Debian и GPT-диск с помощью Docker/Apple `container`; `config.env` хранит пакеты и параметры образа |
| `scripts/test/` | Хостовые проверки гостевых вспомогательных утилит (умолчания для игр, раскладка звука, утилиты DXMT, формат часов, HID, Remote Play и т. д.) |

## Загрузка и сеанс

Лаунчер запускает libkrun с сырым arm64 `Image` (без initramfs) и одним GPT-диском:

- `p1 rootfs` (ext4, метка `rootfs`): минимальный Debian trixie, гостевой слой вспомогательных утилит,
  Mesa Venus/zink, полезная нагрузка DXMT. Лаунчер может пересоздать p1
  из последнего `debian-rootfs.img`, сохранив `p2`.
- `p2 home` (ext4, метка `home`): установка Steam, игры и пользовательские данные; расширяется при
  загрузке.

Командная строка ядра включает `root=PARTLABEL=rootfs rw rootwait`, настроенные по умолчанию значения
`virtio_snd.msg_timeout_ms=10000 idle_poll_us=200 audit=0 zswap.enabled=0` и параметры `steamac.*`
(`steamac.ssh`, `steamac.steam_client`, `steamac.gfx`, `steamac.gpu_mib`, `steamac.swap_mib`,
`steamac.fex_eac`, `steamac.share`, `steamac.share_library`, `steamac.tz`, `steamac.clock24`, размер
курсора). `/etc/fstab` монтирует `PARTLABEL=home` в `/home` с `x-systemd.growfs`.

`steamac-prepare-home.service` форматирует и заполняет раздел home при первой загрузке (или когда
лаунчер создаёт новый пустой диск). `getty@tty1` автоматически входит как `steam`; оболочка запускает
`steamac-session`, который по умолчанию стартует пользовательскую цель `gamescope-session.target` (или
старый сеанс `sway`, когда командная строка ядра содержит `steamac.session=sway`).

В режиме gamescope:

- `gamescope-session.service` (`Type=notify`) запускает `/usr/lib/steamos/gamescope-session`:
  `/usr/games/gamescope --backend drm --steam --keep-alive --xwayland-count 2 ... -- /usr/lib/steamos/gamescope-onready`.
  Gamescope владеет KMS-устройством virtio-gpu; его вывод использует предпочтительный режим
  коннектора (размер окна/дисплея лаунчера), Steam работает на Xwayland `:0`, а игры — на `:1`.
- `gamescope-onready` экспортирует `DISPLAY=:0`, `GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`,
  `ENABLE_GAMESCOPE_WSI=1`, `QT_QPA_PLATFORM=xcb` и `XDG_CURRENT_DESKTOP=gamescope` в
  пользовательский менеджер systemd, уведомляет о готовности и запускает `steam.service`.
- `steam.service` запускает `steamac-steam`. Он при первом запуске устанавливает Steam
  (`steamac-steam-bootstrap`), выполняет хуки перед запуском (`steam-profiles-wait`, `steam-share-library`, `steam-fex-eac`,
  `steam-gfx-path`, `steam-shader-defaults`, `steam-idle-screensaver`, `mac-clock-format`,
  `steam-title-defaults`), выбирает ветку клиента
  (`deck`, `deckbeta` или `frame`, с запасным вариантом входа через QR-код Deck, пока аккаунт не
  запомнен) и запускает Steam с `-gamepadui` (и `-deckard` для Frame).
- `fx-progress-agent.service` и `fx-clipboard-agent.service` подключаются целью сеанса и получают
  `DISPLAY=:0`; агент буфера обмена обслуживает оба сервера Xwayland gamescope.
- `/etc/steamac/gamescope-session.conf` может переопределять `STEAMAC_GAMESCOPE_BACKEND`,
  `STEAMAC_GAMESCOPE_MANGOAPP` или `STEAMAC_GAMESCOPE_EXTRA_ARGS`.
- Старый путь `sway` (`steamac.session=sway`) сохраняет прежнюю конфигурацию `sway` и запускает
  `steamac-steam` из автозапуска sway; это только запасной вариант для отката/отладки.
- Desktop Mode по-прежнему отсутствует (нет Plasma и другого вложенного рабочего стола).

`steamac-swap.service` настраивает zram из `steamac.swap_mib=N`, когда эта функция включена в настройках.

В госте нет браузера: `/usr/local/bin/xdg-open` и `steamac-open-url` передают ссылки http/https через
порт virtio-console `fx.url` лаунчеру, который открывает их в браузере Mac по умолчанию. Часовой пояс Mac
и 12/24-часовой формат времени всегда передаются через `steamac.tz=` и `steamac.clock24=` (если только
командная строка их не переопределяет).

## Хостовый путь вывода изображения и звука

- **Scanout**: `Renderer` использует двойной буферизованный scanout-текстур и загружает/пишет его по
  фоновому пути вместо блокировки главного потока на предыдущем командном буфере. `Presenter` может
  пропускать загрузку/отрисовку scanout, пока непрозрачный слой DXMT-игры закрывает весь вид, а затем
  догоняет при скрытии слоя или перед захватом (`scanoutCatchUp`). `DisplayBackend.Scanout.readyGeneration`
  координирует последний готовый кадр.
- **Темп подачи**: частота обновления гостя не зависит от дисплея Mac. Лаунчер держит кадр на экране
  столько обновлений дисплея, сколько умещается в один кадр гостя (равномерный темп), а `FrameCap.swift`
  экспортирует `steamac_game_present_interval` для опционального хостового ограничения кадров.
  `wmtr_host.m` применяет лимит через `presentDrawable:afterMinimumDuration:` на пути DXMT.
- **Масштаб рендеринга**: `renderScale` (25–100%) масштабирует размер дисплея гостя в пикселях; scanout
  увеличивается до размера окна, опционально с помощью суперразрешения MetalFX. Генерация кадров, если
  включена, использует MetalFX для отображаемых кадров.
- **Звук**: virtio-snd → CoreAudio. `audio-layout` читает карты воспроизведения/захвата VirtIO до запуска
  WirePlumber и записывает правила WirePlumber, включая независимые часы для стерео-воспроизведения и
  захвата. В командной строке ядра тайм-аут управления virtio-snd увеличен до 10 с, чтобы медленное
  разрешение/запуск микрофона не мог затормозить PipeWire. Поблочное отключение микрофона для игры
  использует `PULSE_PROP_steamac_block_record=1` и правило PipeWire Pulse `block-record-stream`.

## DXMT, Vulkan и вспомогательные утилиты совместимости

- **Только KosmicKrisp**: MoltenVK и `--vulkan-driver moltenvk` удалены. Вся работа с Vulkan идёт через
  Venus → virglrenderer → KosmicKrisp → Metal.
- **DXMT по умолчанию**: `Allow DXMT` включён по умолчанию. `steam-dxmt-tool` создаёт тонкие инструменты
  совместимости поверх установленных Proton (ARM64EC поверх Proton 11 ARM64, x86-64 поверх Proton 10.0);
  `steam-compat-default` назначает DXMT-играм соответствующий инструмент. `steam-gfx-path` восстанавливает
  файлы Proton в старых подменённых слоях. D3D12 и нативный Vulkan остаются на Venus; DXMT обрабатывает
  D3D11/D3D10. Внутрипроцессный исполнитель DXMT не является границей безопасности ВМ.
- **Идентичность GPU для игры**: профиль может задавать `STEAMAC_GPU_VENDOR=amd|nvidia`;
  `steam-title-defaults` преобразует это в `DXVK_CONFIG`/`DXMT_CONFIG` `dxgi.customVendorId` /
  `customDeviceId` / `customDeviceDesc`. Патч Mesa
  `0009-venus-per-game-gpu-identity.patch` заставляет физическое устройство Venus сообщать игре выбранную
  идентичность PCI. Патч `0010-venus-DOOM-Eternal-optional-device-features.patch` и
  `/usr/lib/steamac/doom-eternal` обрабатывают запросы лаунчера/функций DOOM Eternal.
- **Умолчания для игр**: `steam-title-defaults` поддерживает встроенные записи параметров запуска
  (Dragon's Dogma 2, PRAGMATA, DOOM Eternal) и слова окружения из профиля, сохраняя правки пользователя
  в Steam и восстанавливая прежние значения, когда драйвер больше не поддерживает нужную функцию.
- **EAC / FEX-EAC**: `steam-fex-eac` (также запускается из `steamac-steam` при включённой
  экспериментальной поддержке), `eac-launch` и скрипты `fex-eac/` подготавливают, собирают и
  устанавливают StonkGuy/FEX `eac-2611` в инструмент совместимости FEX для Steam;
  `steamac-fex-build.service` может запускать сборку как пользовательский юнит. Это экспериментально и
  зависит от инструмента FEX и EAC Runtime в Steam.
- **GE-Proton**: `/usr/local/bin/steamac-ge-proton` скачивает последний релиз GE-Proton с GitHub в
  `~/.local/share/Steam/compatibilitytools.d`.
- **zram / настройка**: `steamac-swap` настраивает zram с ядровым бэкендом LZ4;
  `/etc/sysctl.d/90-steamac-perf.conf` и `/etc/tmpfiles.d/99-steamac-perf.conf` применяют настройку
  памяти/дефрагментации THP в ВМ.

## Что намеренно отсутствует

Автообновление Sparkle, отчёты о сбоях Sentry, отчёты о проблемах, статистика игр, стриминг
Moonlight, GPTK/Neptune/D3DMetal, Desktop Mode/Plasma, слоты A/B SteamOS и initramfs, а также MoltenVK
не входят в этот форк. Gamescope — композитор сеанса Big Picture; Desktop Mode не включён. VR-хост и
гостевая среда выполнения тоже пока не реализованы (существуют только общие заголовки интерфейсов).
