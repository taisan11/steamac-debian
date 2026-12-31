# Настройки

[English](../settings.md) · **Русский** · [简体中文](../zh/settings.md) · [日本語](../ja/settings.md)

← [Руководство](README.md)

**FX Steam Launcher → Settings…** (Cmd+, также работает, когда клавиатурный фокус у гостя). Настройки
сохраняются в домене defaults `es.fxgam.steamac`. Поля с пометкой «applies now» применяются сразу; поля
«next start» требуют перезапуска ВМ (панель Restart внизу или **Restart VM** в меню). Флаги командной
строки переопределяют сохранённые значения на один запуск.

## Основные

- Показывать оверлей загрузки/выключения; показывать карточку «Still working…», когда GPU гостя
  простаивает.
- Открывать в полноэкранном режиме; при закрытии окна: **Shut down SteamOS** или **Suspend**.
- **Use the Mac's time zone and clock format** (по умолчанию включено): передаёт `steamac.tz=` и
  `steamac.clock24=` в гость Debian; `steamac-prepare-home`/`steamac-session` обновляют `/etc/localtime`
  и `TZ`, а `mac-clock-format` обновляет 12/24-часовую настройку Steam. Правки пользователя внутри
  Steam/SteamOS имеют приоритет.
- Обмен буфером обмена: простой текст/HTML и изображения, опционально скрытые элементы менеджеров
  паролей.
- Поведение в фоне: **Mute sound**, **Pause the game** (замораживает только игру в фокусе через
  cgroup v2) и **Lower the game's frame rate** для DXMT-игр, пока активно другое приложение (Off / 30 /
  15 fps; при скрытии/сворачивании — 10 fps). Игра продолжает работать, чтобы онлайн-сеансы не
  отключались.
- Журнал статистики темпа кадров (`--perf-stats`); Report a Problem.

## Экран

- Источник физического размера (auto / DPI / mm), частота обновления, пресеты размера окна, **Guest
  display follows the window size**, **Use the area behind the notch in full screen**.
- **Retina resolution**: дисплей гостя получает плотность пикселей экрана (чёткий интерфейс, пикселей в
  4 раза больше).
- **Render scale** (при следующем запуске): 100% / 75% / 50% / 25% пикселей гостя на пиксель окна. Ниже
  100% гость рендерит меньше пикселей, а scanout увеличивается (лучше всего с включённым суперразрешением
  MetalFX).
- **Metal Performance HUD** (оверлей Apple, Ctrl+Cmd+P).
- **MetalFX super resolution** (по умолчанию выключено): пространственное увеличение изображения гостя до
  размера окна в пикселях.
- **Frame generation** (по умолчанию выключено, GPU с поддержкой macOS 26+): MetalFX вставляет один кадр
  между кадрами игры на всех графических путях; на дисплеях 100 Гц+ игра ограничивается половиной частоты
  обновления.
- **Game frame rate limit** (DXMT, применяется сразу): Off / 30 / 60 fps — хостовое ограничение через
  `presentDrawable:afterMinimumDuration:`. Меньше кадров — меньше нагрева/потребления GPU; у генерации
  кадров собственный темп.

## Мышь

- Захватывать мышь в играх; переопределение автозахвата для игры и список игр (переименовать/удалить).
- **Cursor size**: Small, Medium, Standard/Default, Large, Extra large (по умолчанию — Small). Соответствует
  `steamac.cursor_scale_height`; gamescope использует соответствующие `--cursor-scale-height` / PNG-курсор,
  а запасной вариант со старым sway сопоставляет его с `XCURSOR_SIZE` (`WLR_NO_HARDWARE_CURSORS=1`).

## Контроллер

- Виртуальный контроллер вкл/выкл; выбор физического контроллера; значок игрока у каждого контроллера;
  дополнительные контроллеры как игроки 2–4; замена A/B и X/Y; мёртвая зона; живой тест ввода.
- Проброс DualSense как настоящего HID-устройства (тачпад, движение, подсветка, вибрация), когда
  поддерживается.

## Звук

- Устройство вывода (следовать значению macOS по умолчанию или выбрать устройство CoreAudio),
  громкость/выключение звука, пресет задержки (Low 10 ms / Normal 20 ms / Safe 60 ms).
- Воспроизведение/захват VirtIO используют независимые хостовые часы; `audio-layout` записывает правила
  WirePlumber для сообщённой раскладки каналов (включая стерео-воспроизведение и захват). Тайм-аут
  управления увеличен до 10 с (`virtio_snd.msg_timeout_ms=10000`), чтобы разрешение/запуск микрофона не
  мог затормозить PipeWire.

## Стриминг

- Опциональный хост Moonlight (по умолчанию выключен) для игры в запущенном сеансе ВМ с другого
  устройства; аналогично опциональный LAN Remote Play.

## Игры (профили для игр)

Хранятся для каждого app id Steam независимо от автозахвата мыши:

- **Graphics**: Default (DXMT) / Vulkan / DXMT / GPTK.
- **GPU identity**: Automatic / AMD Radeon RX 6800 XT / NVIDIA GeForce RTX 3070. Гость записывает
  `STEAMAC_GPU_VENDOR=amd|nvidia`; `steam-title-defaults` преобразует это в пользовательские переопределения
  производителя/устройства/описания `DXVK_CONFIG`/`DXMT_CONFIG`, а пропатченный драйвер Venus сообщает игре
  выбранную идентичность PCI.
- **Microphone**: флажок. Выключение добавляет `STEAMAC_DISABLE_MIC=1`; `steam-title-defaults`
  превращает это в `PULSE_PROP_steamac_block_record=1`, а правило PipeWire задаёт `block-record-stream`
  только для этой игры. Воспроизведение остаётся включённым.
- **Launch options**: разделённые пробелами слова `NAME=value`, помещаемые перед `%command%` (не
  произвольная оболочка). До 256 символов; имена начинаются с `VKD3D_`, `DXVK_`, `PROTON_`, `WINE_`,
  `MESA_`, `RADV_`, `VK_`, `DXMT_`, `MTL_` или `STEAMAC_`; значения допускают буквы, цифры и
  `_.,:;+-`. Последнее повторение побеждает. Встроенные в корень/TOML значения `steam-title-defaults`
  всё ещё применяются, когда у профиля нет `env`; правка пользователя в Steam побеждает, а её удаление
  восстанавливает предыдущие параметры запуска.
- Встроенные утилиты для игр: Dragon's Dogma 2 и PRAGMATA (переопределения VKD3D с проверкой функций),
  DOOM Eternal (лаунчер `/usr/lib/steamac/doom-eternal` + опциональные функции устройства).

Профили попадают в гостя через `fx.progress` (`profiles <base64 JSON>`, `profiles-ok … applied|pending`);
гость сохраняет их в `~/.config/steamac/game-profiles.json` и при необходимости просит перезапустить
Steam.

## Шейдеры

- Индикатор/ход компиляции KosmicKrisp, размер и заполнение кэша шейдеров; очистка кэша одной игры или
  всех.
- **Compile shaders without stopping the game**: асинхронная компиляция KosmicKrisp
  (`MESA_KK_ASYNC_DRAWS=0`, когда выключено).

## Дополнительно

- Ресурсы ВМ: vCPU, память (по умолчанию автоматически = половина RAM Mac, 4–16 ГиБ), отображение бюджета
  GPU, **zram swap** (`swapMiB`, по умолчанию 0 = выкл.; 128 МиБ–32768 МиБ с шагом 512 МиБ). Swap
  использует ядровый бэкенд zram LZ4, когда включён.
- SSH (сгенерированный пароль для диска, порт), сеть, LAN Remote Play, образ диска, Create New Disk…,
  Grow Disk…, Shrink Disk…, Reclaim Disk Space…, **Update rootfs…** (скачивает `debian-rootfs.img.gz`
  форка и пересоздаёт p1, сохраняя home), общая папка/точка монтирования/библиотека Steam.
- Клиент Steam: Deck stable / Deck beta / Frame; см. [Использование лаунчера](using.md#клиент-steam).
- **Allow DXMT**: хостовый графический путь wmtr/DXMT (включено по умолчанию); выключение использует
  Vulkan/DXVK.
- **Allow GPTK**: экспериментальный путь через внешний Apple `D3DMetal.framework` (требует Rosetta и
  Proton 11 ARM64).
- Библиотека исполнителя WMTR; **Experimental game support (EAC / FEX-EAC)** передаёт `steamac.fex_eac=1`
  и запускает встроенную утилиту `steam-fex-eac` (включаются инструменты сборки гостя; сначала установите
  Proton Experimental + Proton EasyAntiCheat Runtime).
- RAM/GPU ВМ: KosmicKrisp объявляет бюджет GPU как device-local heap Venus; отчёты Steam/Proton о VRAM
  следуют `steamac.gpu_mib=`. Free page reporting возвращает освобождённые страницы гостя в macOS;
  освобождение памяти при давлении сбрасывает кэши, пока не запущена ни одна игра
  (`--no-free-page-replace`, `--no-memory-reclaim` отключают это).

### Вспомогательные команды внутри гостя

- `steamac-ge-proton` — скачать последний релиз GE-Proton в `~/.local/share/Steam/compatibilitytools.d`.
- `/usr/lib/steamac/steam-fex-eac status` — посмотреть состояние среды EAC/FEX-EAC; `/usr/lib/steamac/steam-fex-eac` подготавливает/восстанавливает
  её с помощью `fex-eac/build-fex.sh` и `install-fex-tool.sh`.
- `steam-title-defaults`, `steam-compat-default`, `steam-gfx-path`, `steam-idle-screensaver` запускаются
  автоматически из `steamac-steam` перед каждым запуском Steam.
