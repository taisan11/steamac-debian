# Сборка из исходников

[English](../building.md) · **Русский** · [简体中文](../zh/building.md) · [日本語](../ja/building.md)

← [Руководство](README.md)

## Требования

- Mac на Apple Silicon с **macOS 27 или новее** (лаунчер и KosmicKrisp нацелены на Metal 4 / macOS 27;
  `build.sh` отказывается работать на более старых хостах, если для разработки не задано
  `STEAMAC_IGNORE_MACOS=1`).
- Xcode (полная установка, включая Metal toolchain; при необходимости `xcodebuild -downloadComponent
  MetalToolchain`), Homebrew, Rust (`rustup`).
- Пакеты Homebrew, используемые сборкой: `meson ninja pkg-config xz sshpass go` (плюс `cmake`, `lld` и
  `pkgconf`/другие зависимости, устанавливаемые скриптами отдельных компонентов).
- Для гостевого образа: Docker/OrbStack с контейнерами arm64 (или CLI Apple `container`) и примерно
  60+ ГиБ свободного места для разреженных образов дисков и тома сборки ядра/rootfs.
- Для сборки x86-64 PE в DXMT: Rosetta (`softwareupdate --install-rosetta`) и контейнер Docker
  `linux/amd64`.
- Опционально GPTK/Neptune: `D3DMetal.framework` и DLL `DXIL` от Apple нужны только для
  опционального пути GPTK, а не для сборки по умолчанию.

Всё записывается в `work/` (игнорируется git).

## Сборка верхнего уровня

```sh
./build.sh            # host stack, guest kernel, Debian rootfs + disk image
./build.sh host       # macOS side only
./build.sh guest      # guest side only (kernel + Debian rootfs/disk)
./build.sh guest-artifacts  # guest artifacts for packaging
./build.sh dxmt       # DXMT/wmtr host executor + guest payloads
./build.sh d3dmetal   # Neptune/D3DMetal adapter + payload
```

`build.sh` — точка входа; отдельные скрипты ниже можно перезапускать независимо.

### Хост (macOS)

```sh
host/kosmickrisp/build.sh        # KosmicKrisp (the only host Vulkan driver)
host/libepoxy/build.sh           # libepoxy 1.5.10
host/virglrenderer/build.sh --neptune
host/virglrenderer/build-neptune-d3dmetal.sh
host/libkrun/build.sh
host/shader-store/build.sh
host/dxmt/build.sh               # DXMT host executor + PE/unix payloads
host/launcher/build.sh           # work/out/steamac-vm + FX Steam Launcher.app
```

Шаги `host/dxmt/build.sh`:

```sh
host/dxmt/build.sh fetch llvm native host pe client payload
# optional ARM64EC (native Proton 11) payloads:
host/dxmt/build.sh pe-arm64ec client-arm64 payload-arm64ec
```

`fetch` применяет закреплённые патчи DXMT/заголовков DirectX; `llvm` собирает статический LLVM 15;
`native` собирает airconv; `host` собирает/тестирует `libwmtr_host.dylib`; `pe` кросс-компилирует DLL
D3D; `client` собирает `winemetal.so` в Linux Docker; `payload` раскладывает
`work/out/dxmt/{x86_64-windows, x86_64-unix}` (и `aarch64-*` для ARM64EC). Гостевая нагрузка копируется
в корневую файловую систему Debian скриптом `scripts/debian/in-container.sh`.

Сборка лаунчера берёт заголовки/библиотеку libkrun из `KRUN_PREFIX` (по умолчанию `work/out/host`) и
создаёт `work/out/steamac-vm` и `work/out/FX Steam Launcher.app`. `host/launcher/bundle.sh` проверяет
квитанции гостевых артефактов перед упаковкой; поскольку гостевые ресурсы больше не входят в
приложение/DMG, приложение во время работы скачивает `Image`, `debian-rootfs.img` и контрольные суммы из
GitHub Releases форка (`GuestAssets.swift`).

### Гостевое ядро

```sh
guest/kernel/build.sh           # work/out/Image, work/out/kernel.config
guest/kernel/build.sh clean     # drop the Docker kernel build volume
sh guest/kernel/check-config.sh guest/kernel/config-steamac
```

Ядро — Linux 7.2.9 с конфигурацией из
`guest/kernel/config/00-base-libkrunfw-aarch64.config` + `20-steamac.config`, сгенерированной в
`guest/kernel/config-steamac`. Оно собирает только встроенные драйверы (`CONFIG_MODULES=n`), с
virtio-gpu, ext4, virtio-net, virtio-snd, uinput/hidraw/hid-playstation, Apple TSO, исправлениями ALSA
virtio, VRR, адаптивным активным ожиданием в простое, zram LZ4 (сжатие по умолчанию) и генерацией LRU.
`guest/kernel/smoke-test.sh` может загрузить его под QEMU.

### Корневая файловая система Debian и диск

```sh
scripts/debian/build.sh         # work/out/debian-rootfs.img + work/out/debian.img
scripts/debian/build-mesa.sh    # Mesa Venus + zink (needs Docker; also used by CI)
```

`scripts/debian/build.sh` запускает `scripts/debian/in-container.sh` в контейнере arm64 Debian trixie
(Docker или Apple `container`; `STEAMAC_RUNNER=container|docker`). Он устанавливает список пакетов из
`scripts/debian/config.env` (минимальный: systemd, gamescope из contrib `trixie-backports` с закреплённой
версией `GAMESCOPE_VERSION=3.16.22+ds-1~bpo13+1`, Xwayland, пакеты `x11-xserver-utils` и `xkb-data`,
PipeWire/WirePlumber, SSH, библиотеки Steam runtime, запасной вариант со старым `sway` и инструменты сборки
`clang cmake ninja-build lld git pkg-config` для FEX), применяет
`guest/debian/overlay`, устанавливает вспомогательные скрипты/юниты из `guest/layer/usr`, добавляет
дерево Mesa Venus и нагрузку DXMT, если она доступна, затем записывает:

- `work/out/debian-rootfs.img` — ext4 rootfs для p1 (3 ГиБ), используется для создания/пересоздания
  дисков;
- `work/out/debian.img` — разреженный GPT-диск с p1 `rootfs` + p2 `home` (размер через `HOME_SIZE_GIB`,
  по умолчанию 64 ГиБ). `scripts/debian/make-disk.py` записывает GPT без loop-устройств.

Раздел home форматируется и заполняется при первой загрузке службой `steamac-prepare-home.service`.

### Запуск

```sh
./run.sh          # boots work/out/debian.img with work/out/Image
work/out/steamac-vm --help
```

`./run.sh` передаёт дополнительные аргументы в `steamac-vm`; лаунчер также может создать новый диск
(`--create-disk PATH [--rootfs IMAGE] [--home-gib N]`) или пересоздать p1 из rootfs
(`--reimage-rootfs DISK [--rootfs IMAGE]`). Консоль по умолчанию — `hvc0`; SSH включён в
dev-лаунчере (`ssh -p 2222 steam@127.0.0.1`, пароль по умолчанию `steam`; релизное приложение
генерирует пароль для каждого диска и хранит его в связке ключей).

Полезные отладочные флаги: `--perf-stats`, `--log FILE`, `--frame-dump PNG`, `--no-net`, `--no-sound`,
`--headless`, `--control-fifo PATH`, `--selftest-*` и `--gptk PATH`.

## Тесты и проверки

Запускайте проверки, относящиеся к вашему изменению:

```sh
python3 scripts/test/gamescope-session.py
python3 scripts/test/audio-layout.py
python3 scripts/test/steam-title-defaults.py
python3 scripts/test/steam-compat-default.py
python3 scripts/test/mac-clock-format.py
# other scripts in scripts/test/*.py and *.sh
sh guest/kernel/check-config.sh guest/kernel/config-steamac
python3 host/launcher/l10n.py check
(cd guest/progress-agent && cargo check --target aarch64-unknown-linux-musl)
```

Самотесты лаунчера работают без ВМ, например:

```sh
work/out/steamac-vm --selftest-display --headless
work/out/steamac-vm --selftest-settings --selftest-out DIR
work/out/steamac-vm --selftest-overlay --selftest-out DIR
work/out/steamac-vm --selftest-pill --selftest-out DIR
work/out/steamac-vm --selftest-remote-play
work/out/steamac-vm --selftest-stream
```

С загруженной ВМ `--input-selftest`, `--resize-selftest`, `--frame-dump` и `--control-fifo` проверяют
реальное взаимодействие с гостем. Новые строки интерфейса должны быть переведены в
`Localizable.xcstrings`: `host/launcher/l10n.py sync` обновляет каталог, а `check --strict` требует
полноты переводов (русский/упрощённый китайский в релизах; японский поддерживается в этом форке).

## CI и релизы

Рабочие процессы GitHub Actions:

- `.github/workflows/release.yml` — определяет изменённые области (Mesa, DXMT, ядро, Debian/гость),
  собирает дерево Mesa Debian, нагрузки DXMT (x86-64 + ARM64EC), гостевое ядро и диск Debian, затем
  публикует GitHub Release (предрелиз `nightly-<UTC timestamp>` или отправленный тег `v*`) с
  `Image.gz`, `debian-rootfs.img.gz`, `debian.img.tar.gz`, `mesa-debian.tar.gz`,
  `dxmt-payload.tar.gz` и `SHA256SUMS`. После задания релиза он запускает хостовый workflow с тегом
  релиза.
- `.github/workflows/host.yml` — собирает macOS-приложение хоста, создаёт ad-hoc DMG
  (`host/launcher/dist.sh --adhoc`) и загружает его в указанный релиз (или в последний существующий
  релиз при ручном запуске). Гостевые ресурсы не входят в сборку; лаунчер скачивает их из последнего
  релиза, содержащего `Image.gz`, `debian-rootfs.img.gz` и `SHA256SUMS`, в
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`.

Для локального релиза `host/launcher/dist.sh` может создать подписанный/нотарифицированный DMG, если
настроен требуемый профиль связки ключей (`--no-notarize` / `--adhoc` для локальных проверок);
`scripts/gpl-sources.sh` создаёт архив исходников GPL/LGPL. Гостевые ресурсы нужно прикрепить из
релизной сборки или собрать локально с помощью `./build.sh`.

## Примечания

- Реализации VR-хоста/гостя пока нет; существуют только заголовки интерфейсов, поэтому шага сборки VR
  нет.
- Сборки EAC/FEX-EAC выполняются внутри гостя во время работы (`steam-fex-eac build` использует
  гостевые `clang`/`cmake`/`ninja`/`lld`/`git` из списка пакетов); сборка пропатченного FEX не входит
  в хостовую сборку.
- Изменение или правка гостевых входных данных делает квитанции сборки недействительными; повторно
  запустите затронутый шаг артефакта.
