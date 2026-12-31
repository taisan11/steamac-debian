# ソースからのビルド

[English](../building.md) · [Русский](../ru/building.md) · [简体中文](../zh/building.md) · **日本語**

← [マニュアル](README.md)

## 必要なもの

- **macOS 27 以降**を実行する Apple Silicon Mac (ランチャーと KosmicKrisp は Metal 4 / macOS 27 を対象とし、
  `build.sh` は開発用に `STEAMAC_IGNORE_MACOS=1` を設定しない限り古いホストを拒否します)。
- Xcode (Metal ツールチェーンを含むフルインストール。必要に応じて `xcodebuild -downloadComponent
  MetalToolchain`)、Homebrew、Rust (`rustup`)。
- ビルドで使う Homebrew パッケージ: `meson ninja pkg-config xz sshpass go` (ほかに `cmake`、`lld`、
  `pkgconf` などの依存は各コンポーネントのスクリプトがインストールします)。
- ゲストイメージ用: arm64 コンテナーが動く Docker/OrbStack (または Apple の `container` CLI) と、
  スパースディスクイメージおよびカーネル/rootfs のビルドボリューム用に約 60 GiB 以上の空き容量。
- DXMT の x86-64 PE ビルド用: Rosetta (`softwareupdate --install-rosetta`) と `linux/amd64` の
  Docker コンテナー。
- 任意の GPTK/Neptune: Apple の `D3DMetal.framework` と `DXIL` DLL は任意の GPTK 経路でのみ必要で、
  既定のビルドには不要です。

すべて `work/` の下に出力されます (git の管理外)。

## トップレベルのビルド

```sh
./build.sh            # host stack, guest kernel, Debian rootfs + disk image
./build.sh host       # macOS side only
./build.sh guest      # guest side only (kernel + Debian rootfs/disk)
./build.sh guest-artifacts  # guest artifacts for packaging
./build.sh dxmt       # DXMT/wmtr host executor + guest payloads
./build.sh d3dmetal   # Neptune/D3DMetal adapter + payload
```

`build.sh` がエントリーポイントで、以下の個別スクリプトは独立して再実行できます。

### ホスト (macOS)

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

`host/dxmt/build.sh` の手順:

```sh
host/dxmt/build.sh fetch llvm native host pe client payload
# optional ARM64EC (native Proton 11) payloads:
host/dxmt/build.sh pe-arm64ec client-arm64 payload-arm64ec
```

`fetch` は固定された DXMT/DirectX ヘッダーのパッチを適用し、`llvm` は静的 LLVM 15 をビルドし、
`native` は airconv をビルドし、`host` は `libwmtr_host.dylib` をビルド/テストし、`pe` は D3D DLL を
クロスビルドし、`client` は Linux Docker 内で `winemetal.so` をビルドし、`payload` は
`work/out/dxmt/{x86_64-windows, x86_64-unix}` (ARM64EC ではさらに `aarch64-*`) を配置します。
ゲストペイロードは `scripts/debian/in-container.sh` が Debian rootfs にコピーします。

ランチャーのビルドは libkrun のヘッダー/ライブラリを `KRUN_PREFIX` (既定 `work/out/host`) から取得し、
`work/out/steamac-vm` と `work/out/FX Steam Launcher.app` を書き出します。`host/launcher/bundle.sh` は
パッケージ前にゲスト成果物のレシートを確認します。ゲストアセットはアプリ/DMG に同梱されなくなったため、
アプリは実行時にフォークの GitHub Releases から `Image`、`debian-rootfs.img`、チェックサムを
ダウンロードします (`GuestAssets.swift`)。

### ゲストカーネル

```sh
guest/kernel/build.sh           # work/out/Image, work/out/kernel.config
guest/kernel/build.sh clean     # drop the Docker kernel build volume
sh guest/kernel/check-config.sh guest/kernel/config-steamac
```

カーネルは Linux 7.2.9 で、設定は `guest/kernel/config/00-base-libkrunfw-aarch64.config` +
`20-steamac.config` にあり、`guest/kernel/config-steamac` に生成されます。組み込みドライバーのみ
(`CONFIG_MODULES=n`) でビルドされ、virtio-gpu、ext4、virtio-net、virtio-snd、uinput/hidraw/
hid-playstation、Apple TSO、ALSA virtio 修正、VRR、適応的アイドルポーリング、zram LZ4 (既定の圧縮) と
LRU generation を含みます。`guest/kernel/smoke-test.sh` で QEMU 上で起動テストできます。

### Debian rootfs とディスク

```sh
scripts/debian/build.sh         # work/out/debian-rootfs.img + work/out/debian.img
scripts/debian/build-mesa.sh    # Mesa Venus + zink (needs Docker; also used by CI)
```

`scripts/debian/build.sh` は arm64 の Debian trixie コンテナー (Docker または Apple `container`、
`STEAMAC_RUNNER=container|docker`) 内で `scripts/debian/in-container.sh` を実行します。
`scripts/debian/config.env` のパッケージ一覧 (最小限: systemd、`trixie-backports` contrib の gamescope、
Xwayland、PipeWire/WirePlumber、SSH、Steam ランタイムライブラリ、レガシーな `sway` フォールバック、
FEX 用ビルドツール `clang cmake ninja-build lld git pkg-config`) を
インストールし、`guest/debian/overlay` を適用し、`guest/layer/usr` のヘルパースクリプト/ユニットを
インストールし、利用可能なら Venus Mesa ツリーと DXMT ペイロードを追加して、次を書き出します:

- `work/out/debian-rootfs.img` — p1 用の ext4 rootfs (3 GiB)。ディスクの作成/再イメージに使用;
- `work/out/debian.img` — p1 `rootfs` + p2 `home` を持つスパース GPT ディスク (サイズは `HOME_SIZE_GIB`、
  既定 64 GiB)。`scripts/debian/make-disk.py` がループデバイスなしで GPT を書き込みます。

home パーティションは初回起動時に `steamac-prepare-home.service` がフォーマットして内容を用意します。

### 実行

```sh
./run.sh          # boots work/out/debian.img with work/out/Image
work/out/steamac-vm --help
```

`./run.sh` は追加引数を `steamac-vm` に渡します。ランチャーは新しいディスクの作成
(`--create-disk PATH [--rootfs IMAGE] [--home-gib N]`) や rootfs からの p1 の再イメージ
(`--reimage-rootfs DISK [--rootfs IMAGE]`) も行えます。既定のコンソールは `hvc0` です。開発用
ランチャーでは SSH が有効です (`ssh -p 2222 steam@127.0.0.1`、既定パスワード `steam`。リリース版アプリは
ディスクごとのパスワードを生成して Keychain に保存します)。

便利なデバッグフラグ: `--perf-stats`、`--log FILE`、`--frame-dump PNG`、`--no-net`、`--no-sound`、
`--headless`、`--control-fifo PATH`、`--selftest-*`、`--gptk PATH`。

## テストとチェック

変更内容に関連するチェックを実行してください:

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

ランチャーのセルフテストは VM なしで実行できます。例:

```sh
work/out/steamac-vm --selftest-display --headless
work/out/steamac-vm --selftest-settings --selftest-out DIR
work/out/steamac-vm --selftest-overlay --selftest-out DIR
work/out/steamac-vm --selftest-pill --selftest-out DIR
work/out/steamac-vm --selftest-remote-play
work/out/steamac-vm --selftest-stream
```

起動済みの VM がある場合、`--input-selftest`、`--resize-selftest`、`--frame-dump`、`--control-fifo` で
実際のゲスト操作をテストできます。新しい UI 文字列は `Localizable.xcstrings` で翻訳してください:
`host/launcher/l10n.py sync` がカタログを更新し、`check --strict` は翻訳の完全性を要求します
(リリースではロシア語/簡体字中国語、日本語はこのフォークで管理)。

## CI とリリース

GitHub Actions ワークフロー:

- `.github/workflows/release.yml` — 変更領域 (Mesa、DXMT、カーネル、Debian/ゲスト) を検出し、Debian の
  Mesa ツリー、DXMT ペイロード (x86-64 + ARM64EC)、ゲストカーネル、Debian ディスクをビルドしてから、
  GitHub Release (プレリリース `nightly-<UTC timestamp>` またはプッシュされた `v*` タグ) を
  `Image.gz`、`debian-rootfs.img.gz`、`debian.img.tar.gz`、`mesa-debian.tar.gz`、`dxmt-payload.tar.gz`、
  `SHA256SUMS` 付きで公開します。リリースジョブの後に、そのリリースタグでホスト用ワークフローを
  ディスパッチします。
- `.github/workflows/host.yml` — macOS ホストアプリをビルドし、ad-hoc DMG
  (`host/launcher/dist.sh --adhoc`) を作成して指定のリリース (手動実行時は最新の既存リリース) に
  アップロードします。ゲストアセットは同梱されず、ランチャーが `Image.gz`、`debian-rootfs.img.gz`、
  `SHA256SUMS` を含む最新リリースから `~/Library/Application Support/es.fxgam.steamac/guest-assets` に
  ダウンロードします。

ローカルリリースでは、必要な Keychain プロファイルが設定されていれば `host/launcher/dist.sh` で
署名/公証済み DMG を作成できます (ローカル確認用に `--no-notarize` / `--adhoc`)。
`scripts/gpl-sources.sh` は GPL/LGPL ソースアーカイブを作成します。ゲストアセットはリリースビルドから
添付するか、`./build.sh` でローカルにビルドしたものを用意する必要があります。

## 注意

- VR のホスト/ゲスト実装はまだ存在せず、インターフェースヘッダーのみがあるため、VR のビルド手順は
  ありません。
- EAC/FEX-EAC のビルドは実行時にゲスト内で行われます (`steam-fex-eac build` はパッケージ一覧の
  ゲスト側 `clang`/`cmake`/`ninja`/`lld`/`git` を使用)。パッチ済み FEX のビルドはホストのビルドには
  含まれません。
- ゲスト入力のローテーションや編集はビルドレシートを無効化します。影響する成果物の手順を再実行してください。
