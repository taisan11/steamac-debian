# 仕組み

[English](../architecture.md) · **日本語**

← [マニュアル](README.md)

`steamac-debian` は Apple Silicon 上で最小構成の Debian trixie ゲストを起動し、`gamescope` の DRM セッションの下で
Valve の ARM64 Steam クライアントを Steam Big Picture として直接起動します。SteamOS はランチャーの Start
ウィンドウで **Start SteamOS** を押した後にのみ起動します。ホストは macOS 27 以降が必要で、ホスト用の
Vulkan ドライバーとして KosmicKrisp (Metal 4) のみを使用します。DXMT が Windows ゲームの既定経路です。

| ディレクトリ | 内容 |
|---|---|
| `host/kosmickrisp/` | KosmicKrisp (Mesa 26.3.2 @ `959338a` とパッチ)、実行時に LLVM なしでビルド、`-Db_ndebug=true`。macOS 26+ / 27+ のみ |
| `host/libepoxy/` | libepoxy 1.5.10、macOS 15.0 向けに固定ソースからビルド |
| `host/virglrenderer/` | Venus、blob scanout、共有メモリ、KosmicKrisp 統合パッチ付きの virglrenderer。実行時に Vulkan ドライバーを開く (`VKR_VULKAN_DRIVER`) |
| `host/libkrun/` | libkrun v2.0.0 と rutabaga_gfx (SteamAC パッチ: macOS ゲストメモリ、blob scanout、ディスプレイリサイズ、CoreAudio、一時停止/再開、wmtr) |
| `host/dxmt/`、`wmtr/` | 固定された DXMT + パッチ、静的 LLVM 15、airconv、x86-64 および ARM64EC ペイロード。`wmtr` は winemetal リモーティング層 (VM プロセス内の `libwmtr_host.dylib`、ゲスト側の `winemetal.so` は virtio-gpu 経由) |
| `host/shader-store/` | ホストのグラフィックススタックが使うシェーダーディスクキャッシュヘルパー |
| `host/launcher/` | `steamac-vm` (Swift/AppKit): Start ウィンドウ、Metal ウィンドウ、MetalFX super resolution、任意のフレーム生成、render scale、DXMT フレーム上限、起動/終了オーバーレイ、入力/コントローラー (uinput/HID パススルー)、音声、クリップボード、ブラウザーリンク転送、共有フォルダー、ネットワーク、SSH、サスペンド、設定 |
| `host/vrhost/` | `include/vrlink.h` (インターフェースヘッダー) のみ。VR ホストの実装はまだこのフォークに含まれていません。 |
| `guest/kernel/` | Linux 7.2.9、すべて組み込み (`CONFIG_MODULES=n`)、4K ページ、FEX 用の Apple TSO、uinput/hidraw/hid-playstation、virtio-snd 修正、適応的アイドルポーリング。設定は `config/` と生成された `config-steamac` |
| `guest/debian/` | Debian trixie 最小オーバーレイ: `gamescope` DRM セッション (`gamescope-session`、`gamescope-onready`、`gamescope-cleanup`、カーソルアセット)、自動ログイン、`steamac-session`、`steamac-steam`、`steamac-steam-bootstrap`、`steamac-prepare-home`、`steamac-mount-share`、`steamac-swap`、`steamac-open-url`/`xdg-open` によるブラウザーリンク転送、networkd/SSH/swap/share ユニット、PipeWire マイクルール、sysctl/THP チューニング、`steamac-ge-proton` |
| `guest/layer/` | Debian rootfs に焼き込まれるゲストヘルパースクリプトとユニット: `steam-*` フック、`steam-title-defaults`、`steam-fex-eac`、`eac-launch`、`fex-eac/` (ビルド済みランタイムのインストールスクリプト)、`doom-eternal`、`audio-layout`、`mac-clock-format`、`steam.service` / `gamescope-session` ユーザーユニット、progress agent ユニット |
| `guest/mesa/` | aarch64 と x86_64/i386 向けの Venus/zink Mesa ICD。`patches/` にローカル Venus/zink パッチ (0003–0010) |
| `guest/progress-agent/` | Rust の `fx-progress-agent`: `fx.progress` 進捗/セッションプロトコル、クリップボード、ゲームパッド HID、スリープ/ウェイク、時計同期、メモリ回収 |
| `guest/vr/` | `include/steamac_vr_guest.h` (インターフェースヘッダー) のみ。VR ランタイムはまだ含まれていません。 |
| `scripts/debian/` | Docker/Apple `container` で Debian rootfs と GPT ディスクをビルド。`config.env` にパッケージとイメージ設定 |
| `scripts/test/` | ゲストヘルパーのホスト側チェック (タイトル既定値、音声レイアウト、DXMT ツール、時計形式、HID、Remote Play など) |

## 起動とセッション

ランチャーは生の arm64 `Image` (initramfs なし) と 1 つの GPT ディスクイメージで libkrun を起動します:

- `p1 rootfs` (ext4、ラベル `rootfs`): Debian trixie minimal、ゲストヘルパーレイヤー、Mesa Venus/zink、
  DXMT ペイロード。ランチャーは `p2` を保持したまま最新の `debian-rootfs.img` から p1 を再イメージできます
  (SteamOS 起動中はシャットダウンして更新後に再起動、未起動時は Start ウィンドウの Settings から直接更新)。
- `p2 home` (ext4、ラベル `home`): Steam のインストール、ゲーム、ユーザーデータ。起動時に拡張されます。

カーネルコマンドラインには `root=PARTLABEL=rootfs rw rootwait`、チューニング済みの既定値
`virtio_snd.msg_timeout_ms=10000 idle_poll_us=200 audit=0 zswap.enabled=0`、および `steamac.*` 設定
(`steamac.ssh`、`steamac.steam_client`、`steamac.gfx`、`steamac.gpu_mib`、`steamac.swap_mib`、
`steamac.fex_eac`、`steamac.share`、`steamac.share_library`、`steamac.tz`、`steamac.clock24`、カーソルサイズ)
が含まれます。`/etc/fstab` は `x-systemd.growfs` 付きで `PARTLABEL=home` を `/home` にマウントします。

`steamac-prepare-home.service` が初回起動時 (またはランチャーが新しい空のディスクを作成したとき) に home
パーティションをフォーマットして内容を用意します。`getty@tty1` は `steam` として自動ログインし、シェルが
`steamac-session` を起動します。`steamac-session` はユーザー用の `gamescope-session.target` を起動します。

セッションの詳細:

- `gamescope-session.service` (`Type=notify`) が `/usr/lib/steamos/gamescope-session` を実行します:
  `/usr/games/gamescope --backend drm --steam --keep-alive --xwayland-count 2 ... -- /usr/lib/steamos/gamescope-onready`。
  Gamescope が virtio-gpu の KMS デバイスを所有し、その出力はコネクターの優先モード
  (ランチャーのウィンドウ/ディスプレイサイズ) を使用します。Steam は Xwayland `:0`、ゲームは `:1` で動きます。
- `gamescope-onready` は `DISPLAY=:0`、`GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`、
  `ENABLE_GAMESCOPE_WSI=1`、`QT_QPA_PLATFORM=xcb`、`XDG_CURRENT_DESKTOP=gamescope` を
  systemd ユーザーマネージャーにエクスポートし、準備完了を通知して `steam.service` を起動します。
- `steam.service` は `steamac-steam` を実行します。初回実行時に Steam をブートストラップし
  (`steamac-steam-bootstrap`)、開始前フック (`steam-profiles-wait`、`steam-share-library`、`steam-fex-eac`、
  `steam-gfx-path`、`steam-shader-defaults`、`steam-idle-screensaver`、`mac-clock-format`、
  `steam-title-defaults`) を実行し、クライアントの
  ブランチ (`deck`、`deckbeta`、`frame`。アカウントが記憶されていない間は Deck の QR サインインに
  フォールバック) を選択して、`-gamepadui` (Frame ではさらに `-deckard`) 付きで Steam を起動します。
- `fx-progress-agent.service` と `fx-clipboard-agent.service` はセッションターゲットから起動され、
  `DISPLAY=:0` を受け取ります。クリップボードエージェントは両方の gamescope Xwayland サーバーを扱います。
- `/etc/steamac/gamescope-session.conf` で `STEAMAC_GAMESCOPE_BACKEND`、
  `STEAMAC_GAMESCOPE_MANGOAPP`、`STEAMAC_GAMESCOPE_EXTRA_ARGS` を上書きできます。
- Desktop Mode は引き続きありません (Plasma などのネストされたデスクトップはありません)。

`steamac-swap.service` は設定で有効にした場合、`steamac.swap_mib=N` に従って zram を設定します。

ゲストにはブラウザーがありません: `/usr/local/bin/xdg-open` と `steamac-open-url` が http/https リンクを
`fx.url` virtio-console ポート経由でランチャーへ転送し、ランチャーが Mac の既定ブラウザで開きます。
Mac のタイムゾーンと 12/24 時間形式は常に `steamac.tz=` と `steamac.clock24=` として渡されます
(コマンドラインで上書きしない限り)。Mac のキーボード レイアウトは `steamac.xkb=` で起動時に渡され、
その後は fx.progress の `keyboard-layout` で入力ソースの変更に追従します。ゲストの
`/usr/lib/steamac/steam-keyboard` が gamescope の Xwayland に `setxkbmap` で適用します。

## ホストの表示と音声パス

- **Scanout**: `Renderer` はダブルバッファーの scanout テクスチャを使い、前のコマンドバッファーでメイン
  スレッドをブロックせず、バックグラウンド経路でアップロード/書き込みを行います。`Presenter` は不透明な
  DXMT ゲームレイヤーがビュー全体を覆っている間は scanout のアップロード/描画をスキップし、レイヤーが
  隠れたときやキャプチャ前に追いつきます (`scanoutCatchUp`)。`DisplayBackend.Scanout.readyGeneration`
  が最新の準備完了フレームを調整します。
- **Present pacing**: ゲストのリフレッシュレートは Mac のディスプレイとは独立です。ランチャーは 1 つの
  ゲストフレームに収まる範囲のディスプレイリフレッシュ全体にわたってフレームを画面上に保持し (均等な
  ペーシング)、`FrameCap.swift` が任意のホストフレーム上限用に `steamac_game_present_interval` を
  エクスポートします。`wmtr_host.m` は DXMT 経路で `presentDrawable:afterMinimumDuration:` を使って上限を
  適用します。
- **Render scale**: `renderScale` (25–100%) がゲストディスプレイのピクセルサイズを拡縮し、scanout は
  必要に応じて MetalFX super resolution も使ってウィンドウへアップスケールされます。フレーム生成が
  有効な場合、提示されるフレームに MetalFX が使われます。
- **Audio**: virtio-snd → CoreAudio。`audio-layout` は WirePlumber の起動前に VirtIO の再生/録音マップを
  読み取り、ステレオ再生/録音の独立クロックを含む WirePlumber ルールを書き込みます。カーネルコマンドライン
  は virtio-snd の制御タイムアウトを 10 秒に引き上げるため、マイク権限/起動の遅さが PipeWire を
  止めることはありません。ゲームごとのマイクブロックには `PULSE_PROP_steamac_block_record=1` と PipeWire
  Pulse の `block-record-stream` ルールを使います。

## DXMT、Vulkan、互換性ヘルパー

- **KosmicKrisp のみ**: MoltenVK と `--vulkan-driver moltenvk` は削除されました。すべての Vulkan 処理は
  Venus → virglrenderer → KosmicKrisp → Metal を通ります。
- **DXMT が既定**: `Allow DXMT` は既定でオンです。`steam-dxmt-tool` はインストール済みの Proton 上に
  薄い互換ツールをビルドします (ARM64EC は Proton 11 ARM64 上、x86-64 は Proton 10.0 または x86-64 Proton Experimental 上)。
  `steam-compat-default` が DXMT ゲームを対応するツールに割り当てます。`steam-gfx-path` は古いレイヤーで
  入れ替えられた Proton ファイルを復元します。D3D12 とネイティブ Vulkan は Venus のままで、DXMT が
  D3D11/D3D10 を扱います。DXMT のプロセス内エグゼキューターは VM のセキュリティ境界ではありません。
- **ゲーム別 GPU identity**: プロファイルで `STEAMAC_GPU_VENDOR=amd|nvidia` を設定でき、
  `steam-title-defaults` がそれを `DXVK_CONFIG`/`DXMT_CONFIG` の `dxgi.customVendorId` /
  `customDeviceId` / `customDeviceDesc` に変換します。Mesa パッチ
  `0013-venus-per-game-gpu-identity.patch` は Venus の物理デバイスが選択された PCI identity をゲームに
  報告するようにします。パッチ `0011-venus-create-devices-without-missing-raster-features.patch` と
  `/usr/lib/steamac/doom-eternal` が DOOM Eternal のランチャー/機能要求を処理します。
- **Title defaults**: `steam-title-defaults` は組み込みの起動オプション項目 (Dragon's Dogma 2、PRAGMATA、
  DOOM Eternal) とプロファイル指定の環境変数語を管理し、Steam 内でのユーザー編集を保持しつつ、ドライバーが
  必要な機能をサポートしなくなった場合は以前の値を復元します。
- **EAC / FEX-EAC**: `steam-fex-eac` (実験的サポートが有効な場合は `steamac-steam` からも実行)、
  `eac-launch`、`fex-eac/` スクリプトが、ビルド済みの StonkGuy/FEX `eac-2611.9` ペイロードを展開して
  Steam の FEX 互換ツールにインストールします。VRChat には `eac-launch` の起動オプションを設定し、
  `steam-compat-default` は VRChat や検出したアンチチートタイトルに ARM64EC DXMT ツールを割り当てず、
  x86-64 DXMT ツール (または Proton Experimental) を選びます。Steam 実行中に FEX ツールが更新された場合は
  `steamac-fex-watch.service` がパッチ版を戻します。ペイロードは GitHub Actions (`.github/workflows/fex.yml`)
  でビルドされ、リリース rootfs (`/usr/lib/steamac/fex-eac/prebuilt.tar.gz`) に同梱されるとともに、
  リリースアセット `fex-eac-linux-arm64.tar.gz` としても公開されます。ゲストには FEX をビルドするための
  ツールチェーンはありません。これは実験的であり、Steam の FEX ツールと EAC Runtime に依存します。
- **GE-Proton**: `/usr/local/bin/steamac-ge-proton` が GitHub から最新の GE-Proton リリースを
  `~/.local/share/Steam/compatibilitytools.d` にダウンロードします。
- **zram / チューニング**: `steamac-swap` がカーネルの LZ4 バックエンドで zram を設定し、
  `/etc/sysctl.d/90-steamac-perf.conf` と `/etc/tmpfiles.d/99-steamac-perf.conf` が VM のメモリ/THP
  デフラグチューニングを適用します。

## 意図的に含まれていないもの

Sparkle 自動アップデート、Sentry クラッシュレポート、問題レポート、ゲーム統計、Moonlight
ストリーミング、GPTK/Neptune/D3DMetal、Desktop Mode/Plasma、A/B の SteamOS スロットと initramfs、
および MoltenVK はこのフォークに含まれていません。Gamescope が Big Picture セッションの
コンポジターで、Desktop Mode は含まれていません。VR のホスト/ゲストランタイムもまだ実装されて
いません (共有インターフェースヘッダーのみ存在します)。
