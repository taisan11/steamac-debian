# 从源码构建

[English](../building.md) · [Русский](../ru/building.md) · **简体中文** · [日本語](../ja/building.md)

← [手册](README.md)

## 环境要求

- 运行 **macOS 27 或更新版本** 的 Apple Silicon Mac（启动器与 KosmicKrisp 面向 Metal 4 /
  macOS 27；`build.sh` 会拒绝较旧的宿主，除非为开发设置 `STEAMAC_IGNORE_MACOS=1`）。
- Xcode（完整安装，包括 Metal 工具链；如需请运行 `xcodebuild -downloadComponent
  MetalToolchain`）、Homebrew、Rust（`rustup`）。
- 构建使用的 Homebrew 包：`meson ninja pkg-config xz sshpass go`（以及 `cmake`、
  `lld` 和各个组件脚本安装的 `pkgconf`/其他依赖）。
- 客户机映像：带 arm64 容器的 Docker/OrbStack（或 Apple 的 `container` CLI），以及
  约 60+ GiB 空闲空间用于稀疏磁盘映像和内核/rootfs 构建卷。
- DXMT x86-64 PE 构建：Rosetta（`softwareupdate --install-rosetta`）和 `linux/amd64`
  Docker 容器。
- 可选 GPTK/Neptune：Apple 的 `D3DMetal.framework` 与 `DXIL` DLL 仅可选 GPTK 路径需要，
  默认构建不需要。

所有内容写入 `work/`（git 忽略）。

## 顶层构建

```sh
./build.sh            # host stack, guest kernel, Debian rootfs + disk image
./build.sh host       # macOS side only
./build.sh guest      # guest side only (kernel + Debian rootfs/disk)
./build.sh guest-artifacts  # guest artifacts for packaging
./build.sh dxmt       # DXMT/wmtr host executor + guest payloads
./build.sh d3dmetal   # Neptune/D3DMetal adapter + payload
```

`build.sh` 是入口；下面的各个脚本可以单独重新运行。

### 宿主（macOS）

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

`host/dxmt/build.sh` 步骤：

```sh
host/dxmt/build.sh fetch llvm native host pe client payload
# optional ARM64EC (native Proton 11) payloads:
host/dxmt/build.sh pe-arm64ec client-arm64 payload-arm64ec
```

`fetch` 应用固定的 DXMT/DirectX 头文件补丁；`llvm` 构建静态 LLVM 15；`native`
构建 airconv；`host` 构建/测试 `libwmtr_host.dylib`；`pe` 交叉构建 D3D DLL；`client`
在 Linux Docker 中构建 `winemetal.so`；`payload` 暂存 `work/out/dxmt/{x86_64-windows,
x86_64-unix}`（ARM64EC 另含 `aarch64-*`）。客户机负载由
`scripts/debian/in-container.sh` 复制进 Debian rootfs。

启动器构建从 `KRUN_PREFIX`（默认 `work/out/host`）获取 libkrun 头文件/库，并
写入 `work/out/steamac-vm` 与 `work/out/FX Steam Launcher.app`。`host/launcher/bundle.sh`
在打包前检查客户机构建产物回执；由于客户机资源不再打包进应用/DMG，应用在运行时
从本分支的 GitHub Releases 下载 `Image`、`debian-rootfs.img` 和校验和（`GuestAssets.swift`）。

### 客户机内核

```sh
guest/kernel/build.sh           # work/out/Image, work/out/kernel.config
guest/kernel/build.sh clean     # drop the Docker kernel build volume
sh guest/kernel/check-config.sh guest/kernel/config-steamac
```

内核是 Linux 7.2.9，配置位于 `guest/kernel/config/00-base-libkrunfw-aarch64.config`
+ `20-steamac.config`，生成到 `guest/kernel/config-steamac`。它只构建内置驱动
（`CONFIG_MODULES=n`），包括 virtio-gpu、ext4、virtio-net、virtio-snd、uinput/hidraw/
hid-playstation、Apple TSO、ALSA virtio 修复、VRR、自适应空闲轮询、zram LZ4（默认
压缩）和 LRU generation。`guest/kernel/smoke-test.sh` 可以在 QEMU 下启动它。

### Debian rootfs 与磁盘

```sh
scripts/debian/build.sh         # work/out/debian-rootfs.img + work/out/debian.img
scripts/debian/build-mesa.sh    # Mesa Venus + zink (needs Docker; also used by CI)
```

`scripts/debian/build.sh` 在 arm64 Debian trixie 容器中运行 `scripts/debian/in-container.sh`
（Docker 或 Apple `container`；`STEAMAC_RUNNER=container|docker`）。它安装
`scripts/debian/config.env` 中的软件包列表（保持最小：systemd、来自 `trixie-backports` contrib 的
gamescope、Xwayland、PipeWire/WirePlumber、SSH、Steam 运行时库、旧版 `sway` 回退，以及用于 FEX 的构建工具
`clang cmake ninja-build lld git pkg-config`），应用 `guest/debian/overlay`，安装 `guest/layer/usr` 中的辅助脚本/单元，
在可用时加入 Venus Mesa 树与 DXMT 负载，然后写入：

- `work/out/debian-rootfs.img` — p1 的 ext4 rootfs（3 GiB），用于创建/重建磁盘；
- `work/out/debian.img` — 含 p1 `rootfs` + p2 `home` 的稀疏 GPT 磁盘（大小由 `HOME_SIZE_GIB`
  指定，默认 64 GiB）。`scripts/debian/make-disk.py` 无需 loop 设备即可写入 GPT。

home 分区在首次启动时由 `steamac-prepare-home.service` 格式化并填充。

### 运行

```sh
./run.sh          # boots work/out/debian.img with work/out/Image
work/out/steamac-vm --help
```

`./run.sh` 把额外参数传给 `steamac-vm`；启动器也可以创建新磁盘
（`--create-disk PATH [--rootfs IMAGE] [--home-gib N]`）或从 rootfs 重建 p1
（`--reimage-rootfs DISK [--rootfs IMAGE]`）。默认控制台为 `hvc0`；开发启动器启用 SSH
（`ssh -p 2222 steam@127.0.0.1`，默认密码 `steam`；发行版应用为每个磁盘生成密码并存入钥匙串）。

有用的调试标志包括 `--perf-stats`、`--log FILE`、`--frame-dump PNG`、`--no-net`、
`--no-sound`、`--headless`、`--control-fifo PATH`、`--selftest-*` 和 `--gptk PATH`。

## 测试与检查

运行与你的改动相关的检查：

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

启动器自检无需虚拟机即可运行，例如：

```sh
work/out/steamac-vm --selftest-display --headless
work/out/steamac-vm --selftest-settings --selftest-out DIR
work/out/steamac-vm --selftest-overlay --selftest-out DIR
work/out/steamac-vm --selftest-pill --selftest-out DIR
work/out/steamac-vm --selftest-remote-play
work/out/steamac-vm --selftest-stream
```

在已启动的虚拟机中，`--input-selftest`、`--resize-selftest`、`--frame-dump` 与 `--control-fifo`
用于测试真实客户机交互。保持新 UI 字符串在 `Localizable.xcstrings` 中已翻译：
`host/launcher/l10n.py sync` 更新目录，`check --strict` 要求完整翻译（发行版包含俄文/简体中文；日文在此分支中维护）。

## CI 与发布

GitHub Actions 工作流：

- `.github/workflows/release.yml` — 检测改动的区域（Mesa、DXMT、内核、Debian/客户机），
  构建 Debian Mesa 树、DXMT 负载（x86-64 + ARM64EC）、客户机内核和 Debian 磁盘，
  然后发布 GitHub Release（预发布 `nightly-<UTC timestamp>` 或推送的 `v*` 标签），包含
  `Image.gz`、`debian-rootfs.img.gz`、`debian.img.tar.gz`、`mesa-debian.tar.gz`、
  `dxmt-payload.tar.gz` 与 `SHA256SUMS`。发布任务完成后，它用发布标签触发宿主工作流。
- `.github/workflows/host.yml` — 构建 macOS 宿主应用，制作 ad-hoc DMG
  （`host/launcher/dist.sh --adhoc`）并上传到给定发布（手动运行时为最新的现有
  发布）。客户机资源不打包在内；启动器从包含 `Image.gz`、`debian-rootfs.img.gz` 和 `SHA256SUMS`
  的最新发布下载到 `~/Library/Application Support/es.fxgam.steamac/guest-assets`。

本地发布时，若配置了所需的钥匙串描述文件，`host/launcher/dist.sh` 可以生成已签名/公证的 DMG
（`--no-notarize` / `--adhoc` 用于本地检查）；`scripts/gpl-sources.sh`
生成 GPL/LGPL 源码归档。客户机资源必须来自发布构建或使用 `./build.sh` 本地构建后附加。

## 备注

- VR 宿主/客户机实现尚不存在；只有接口头文件，因此没有 VR 构建步骤。
- EAC/FEX-EAC 构建在运行时于客户机内进行（`steam-fex-eac build` 使用软件包列表中的客户机
  `clang`/`cmake`/`ninja`/`lld`/`git`）；构建打过补丁的 FEX 不属于宿主构建。
- 轮换或编辑客户机输入会使构建回执失效；请重新运行受影响的构件步骤。
