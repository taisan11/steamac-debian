# Драйверы Vulkan, DXMT и совместимость

[English](../vulkan-drivers.md) · **Русский** · [简体中文](../zh/vulkan-drivers.md) · [日本語](../ja/vulkan-drivers.md)

← [Руководство](README.md)

## Графические пути

| Путь | Когда | Как работает |
|---|---|---|
| **DXMT** (по умолчанию для Windows D3D11/10) | `Allow DXMT` включён по умолчанию; профиль игры может выбрать DXMT | `d3d11`/`dxgi`/`d3d10core` + `winemetal` DXMT общаются через virtio-gpu (wmtr) с `libwmtr_host.dylib` внутри процесса ВМ на Mac, который представляет `CAMetalLayer` напрямую в Metal |
| **Vulkan → Venus → KosmicKrisp** | `Allow DXMT` выключен или профиль игры выбирает Vulkan | Гостевой Vulkan/DXVK/vkd3d-proton → Venus ICD → virglrenderer → KosmicKrisp (Mesa на Metal 4) |
| **GPTK / Neptune** (опционально, экспериментально) | Профиль игры выбирает GPTK (или `--gptk PATH`); требует Rosetta и Proton 11 ARM64 | `D3DMetal.framework` Apple (предоставляется пользователем) через адаптер Neptune/D3DMetal |

**KosmicKrisp — единственный хостовый драйвер Vulkan.** MoltenVK удалён из этого форка; `--vulkan-driver
moltenvk` и старый выбор драйвера не поддерживаются. Хост должен работать на macOS 27 или новее.
KosmicKrisp находится в `host/kosmickrisp/` (Mesa 26.3.2 @ `959338a` плюс локальные патчи) и загружается
во время работы в virglrenderer через
`VKR_VULKAN_DRIVER=@rpath/libvulkan_kosmickrisp.dylib`. Оверлей загрузки записывает путь как
`Venus → KosmicKrisp`.

Хост проверяет, доступен ли для записи кэш модулей Metal, перед инициализацией Metal; если нет, он
перенаправляет Metal в `~/Library/Caches/es.fxgam.steamac/metal-compiler` и записывает это решение в
журнал. Неудавшийся конвейер хоста становится заглушкой в virglrenderer (отрисовка/dispatch
отбрасываются) вместо передачи `VK_NULL_HANDLE` гостю.

Смена версий Mesa/KosmicKrisp меняет UUID кэша конвейеров Venus, поэтому кэши шейдеров пересобираются при
первом запуске после обновления.

## Подробности DXMT

- DXMT собран из закреплённых исходников в `host/dxmt/` с патчами, статическим LLVM 15, airconv и
  нагрузками x86-64 и ARM64EC (`guest/layer` устанавливает их в `/usr/lib/steamac/dxmt/`).
- Перед запуском Steam `steam-dxmt-tool` создаёт тонкие инструменты совместимости поверх установленных
  Proton: **SteamMac DXMT (ARM64EC)** из **Proton 11.0 (ARM64)** с нагрузкой ARM64EC и **SteamMac DXMT
  (x86-64)** из **Proton 10.0** с нагрузкой x86-64. Инструменты используют симлинки на установленный
  Proton, поэтому обновления Proton применяются автоматически.
- `steam-compat-default` назначает подходящим Windows-играм соответствующий инструмент DXMT (ARM64EC,
  когда доступен, иначе x86-64), когда DXMT разрешён. Подходящие игры — установленные Windows-игры
  (`libraryfolders.vdf`/`appcache`), кроме игр с выбранным пользователем инструментом совместимости Steam.
  Подстановочный знак `0` никогда не используется. Выключение DXMT удаляет эти назначения при следующем
  запуске Steam.
- `steam-gfx-path` возвращает файлы Proton, которые подменяли старые слои.
- Нативный Vulkan и D3D12 (vkd3d-proton) остаются на Venus. DXMT предназначен для D3D11/D3D10 (не D3D9).
  У DXMT нет stream output и есть другие пробелы совместимости; ожидайте компиляцию шейдеров Metal при
  первом использовании.
- **Безопасность:** при включённом DXMT гостевые программы могут выполнять код в процессе ВМ на Mac с
  правами вашего пользователя. Исполнитель и протокол сырых хостовых адресов DXMT не являются границей
  безопасности ВМ. Включайте только для доверенного гостевого ПО.

`wmtr_host.m` также реализует хостовое ограничение кадров DXMT: когда в Настройки → Экран → **Game frame
rate limit** задан лимит (или действует фоновое ограничение кадров), `steamac_game_present_interval`
передаётся в `presentDrawable:afterMinimumDuration:` для представлений DXMT.

## Идентичность GPU для игры

Настройки → Игры (профиль игры) → **GPU identity** записывает `STEAMAC_GPU_VENDOR=amd|nvidia` в
окружение запуска профиля. Перед запуском Steam `steam-title-defaults` преобразует это в записи
`DXVK_CONFIG` и `DXMT_CONFIG`:

- `amd`: `dxgi.customVendorId=1002;dxgi.customDeviceId=73bf;dxgi.customDeviceDesc="AMD Radeon RX 6800 XT"`
- `nvidia`: `dxgi.customVendorId=10de;dxgi.customDeviceId=2484;dxgi.customDeviceDesc="NVIDIA GeForce RTX 3070"`

Патч гостевого драйвера Venus `guest/mesa/patches/0009-venus-per-game-gpu-identity.patch` также заставляет
физическое устройство Vulkan сообщать этот PCI-производителя/устройство/имя, когда у процесса задан
`STEAMAC_GPU_VENDOR` (базовый UUID устройства сохраняется для сопоставления адаптеров). Пересоберите Mesa
Debian (`scripts/debian/build-mesa.sh`) после изменения патчей Mesa.

## DOOM Eternal и умолчания для игр

- Патч `guest/mesa/patches/0010-venus-DOOM-Eternal-optional-device-features.patch` нормализует
  необязательные запросы функций устройства от DOOM Eternal на Venus.
- `/usr/lib/steamac/doom-eternal` запускает `DOOMEternalx64vk.exe` напрямую вместо необязательного
  лаунчера idTech, по умолчанию задаёт `STEAMAC_GPU_VENDOR=amd` и устанавливает
  `VN_PERF=no_async_set_alloc`, чтобы хост обрабатывал выделение сэмплеров пула кадров.
  `steam-title-defaults` устанавливает обёртку как параметр запуска DOOM Eternal (782330), сохраняя
  правки пользователя.
- `steam-title-defaults` также хранит встроенные умолчания параметров запуска VKD3D для Dragon's Dogma 2
  и PRAGMATA, включаемые с проверкой того, что объявляет устройство Venus.

## Опциональный GPTK (D3DMetal)

`host/virglrenderer` включает адаптер Neptune/D3DMetal (собирается с помощью `./build.sh d3dmetal`;
требует `D3DMetal.framework` из собственной установки пользователя, не распространяется). Включайте его
для игры через профиль GPTK или `--gptk PATH`; нужны Rosetta и Proton 11 ARM64. См. переключатель в
[Настройках](settings.md).

## Известные графические ограничения

- Уровень функций D3D12 на KosmicKrisp (vkd3d-proton) обычно 12_0; SM 6.0 обычно, с явными
  переопределениями, такими как `VKD3D_SHADER_MODEL=6_6`, для игр, которые его проверяют. Денормали не
  сохраняются на GPU Apple, поэтому SM 6.2+ нельзя предложить нативно.
- Разреженные 3D-текстуры недоступны на Metal; некоторые аспекты тайловых ресурсов отличаются.
- `logicOp` недоступен; zink выдаёт предупреждение.
- VR в этом форке не поддерживается (пока нет VR-хоста/среды выполнения/интеграции `vrclient` в Proton).
