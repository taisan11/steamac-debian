<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
Форк <a href="https://github.com/fxgl/steamac">steamac</a>: лёгкая VM на Apple Silicon, которая загружает минимальный
Debian trixie и запускает ARM64-клиент Steam сразу в Steam Big Picture под <code>sway</code>.
Графический драйвер хоста: только KosmicKrisp (Metal 4).
</p>

<p align="center">
<a href="manual/README.md">Manual (English)</a> · <a href="manual/ja/README.md">マニュアル (日本語)</a>
</p>

## Отличия от upstream

- **Только KosmicKrisp**: MoltenVK удалён; требуется **macOS 27+** на Apple silicon.
- **Гостевая ОС Debian, только Big Picture**: Debian trixie minimal на одном GPT-диске (rootfs + home, ext4).
  Нет Desktop Mode, Plasma, gamescope, A/B-слотов и initramfs; сессия `sway` запускает Steam Big Picture.
- **DXMT по умолчанию**: Windows-игры используют DXMT (D3D11/10 напрямую в Metal), если профиль игры не выбирает
  Vulkan или GPTK. Исполнитель хоста — `wmtr` (`libwmtr_host.dylib`).
- **Лёгкий хост и ядро**: удалены Sentry, игровая статистика и Sparkle/автообновление. Гостевое ядро Linux 7.2.9
  минимизировано: `CONFIG_MODULES=n`, без драйверов и ФС, нужных только Frame/SteamOS.
- **Улучшенный вывод изображения**: двойная буферизация scanout и асинхронная загрузка вне главного потока,
  пропуск загрузки scanout под непрозрачным слоем DXMT-игры, MetalFX super resolution и 2× frame generation,
  render scale (25–100%), ограничение FPS DXMT (передний/фоновый/скрытый режим).
- **Помощники совместимости**: GPU identity для игры (`STEAMAC_GPU_VENDOR=amd|nvidia`), отключение микрофона для
  игры, лаунчер DOOM Eternal, zram swap (по умолчанию 0, LZ4), sysctl/THP-тюнинг, помощники EAC/FEX-EAC
  (`steam-fex-eac`, `eac-launch`, `fex-eac/`), установщик GE-Proton `steamac-ge-proton` в госте.
- **Гостевые компоненты скачиваются с GitHub**: `Image`, `debian-rootfs.img`, `gvproxy` не входят в DMG;
  загружаются из GitHub Releases форка с проверкой SHA-256 в
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`.

## Требования

- Mac на Apple silicon с macOS 27 или новее.
- Аккаунт Steam.
- Для сборки: Xcode, Homebrew, Rust, Docker или Apple `container`.

## Документация

- [Manual (English)](manual/README.md)
- [マニュアル (日本語)](manual/ja/README.md)
- [Building from source](manual/building.md) · [Settings](manual/settings.md) · [Status](manual/status.md)

## Лицензия

Форк FX Steam Launcher (Apache-2.0, © 2026 FX GAMES FZ LLC). Части гостевых помощников и патчей Mesa
адаптированы из публичных форков StonkGuy/steamac, r-fallingstar/steamac-lite и Ralsei-x64/Stella; см. `NOTICE`.
Steam, SteamOS, Steam Deck и Steam Frame — товарные знаки Valve Corporation. Проект не связан с Valve.
