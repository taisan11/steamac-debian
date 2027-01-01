# 設定

[English](../settings.md) · **日本語**

← [マニュアル](README.md)

**FX Steam Launcher → Settings…** (Cmd+。ゲストがキーボードフォーカスを持っていても有効)。設定は
`es.fxgam.steamac` の defaults ドメインに保存されます。「applies now」と表示された項目は即時反映、
「next start」の項目は VM の再起動が必要です (下部の再起動バー、またはメニューの **Restart VM**)。
コマンドラインフラグは 1 回の起動に限り保存値を上書きします。

## General

- 起動/終了オーバーレイの表示、ゲスト GPU がアイドルになったときの「Still working…」カードの表示、
  シェーダー コンパイル中の「Compiling shaders…」カードの表示 (オフにできる)。
- Mac のキーボード レイアウトに追従: SteamOS 内の Steam Big Picture とゲームが、Mac で選択中の
  キーボード レイアウト (日本語 JIS の記号を含む) で入力します。Mac の入力ソースを切り替えると即時反映され、
  起動時は `steamac.xkb=` でゲストへ渡されます。
- フルスクリーンで開く、ウィンドウを閉じたときの動作: **Shut down SteamOS** または **Suspend**。
- Mac のタイムゾーンと 12/24 時間形式が常にゲストへ渡されます (`steamac.tz=`、`steamac.clock24=`)。
  `steamac-prepare-home`/`steamac-session` が `/etc/localtime` と `TZ` を更新し、`mac-clock-format` が
  Steam の 12/24 時間設定を更新します。Steam/SteamOS 内でのユーザー編集が優先されます。
- クリップボード共有: プレーンテキスト/HTML テキストと画像、任意でパスワードマネージャーの concealed
  項目も共有。
- バックグラウンド時の動作: **Mute sound**、**Pause the game** (cgroup v2 でフォーカス中のゲームのみ凍結)、
  **Lower the game's frame rate** (別のアプリがアクティブな間、DXMT ゲームのフレームレートを Off / 30 /
  15 fps に制限。非表示/最小化時は 10 fps に低下)。ゲームは動き続けるため、オンラインセッションの接続は
  維持されます。
- フレームペーシング統計ログ (`--perf-stats`)。

## Display

- 物理サイズの取得元 (auto / DPI / mm)、リフレッシュレート、ウィンドウサイズのプリセット、
  **Guest display follows the window size**、**Use the area behind the notch in full screen**。
- **Retina resolution**: ゲストディスプレイに画面の画素密度を与えます (シャープな UI、4 倍の画素数)。
- **Render scale** (next start): ウィンドウ 1 画素あたりのゲスト画素を 100% / 75% / 50% / 25% で指定。
  100% 未満ではゲストの描画画素数が減り、scanout がアップスケールされます (MetalFX super resolution
  がオンのとき最適)。
- **Metal Performance HUD** (Apple のオーバーレイ、Ctrl+Cmd+P)。
- **MetalFX super resolution** (既定オフ): ゲスト映像をウィンドウの画素サイズへ空間アップスケール。
- **Frame generation** (既定オフ、macOS 26+ 対応 GPU): すべてのグラフィックス経路で MetalFX がゲーム
  フレーム間に 1 フレーム挿入します。100 Hz 以上のディスプレイでは、ゲームはリフレッシュレートの半分に
  制限されます。
- **Game frame rate limit** (DXMT、即時反映): Off / 30 / 60 fps。`presentDrawable:afterMinimumDuration:`
  によるホスト側上限。フレーム数が減ると発熱/GPU 消費電力が下がります。フレーム生成には独自のペーシングが
  あります。

## Controls

- Ctrl+Option でマウスを解放 (Ctrl+Cmd+G で切り替え)。フォーカス中のゲームではクリックでポインターを
  キャプチャします。
- **Cursor size**: Small、Medium、Standard/Default、Large、Extra large（既定は Small）。`steamac.cursor_scale_height` に対応し、
  gamescope は対応する `--cursor-scale-height` / カーソル PNG を使います。
- 仮想コントローラー数 0(Off)〜4(fx.pad ポート、次回起動時)、使用する物理コントローラーの選択、
  コントローラーごとのプレイヤーバッジ、A/B と X/Y の入れ替え、デッドゾーン、ライブ
  入力テスト。
- 対応時は DualSense を実際の HID デバイスとしてパススルー (タッチパッド、モーション、ライト、ランブル)。

## Sound

- 出力デバイス (macOS の既定に追従、または CoreAudio デバイスを選択)、音量/ミュート、レイテンシ
  プリセット (Low 10 ms / Normal 20 ms / Safe 60 ms)。
- VirtIO の再生/録音は独立したホストクロックを使います。`audio-layout` が報告されたチャンネルレイアウト
  (ステレオ再生+録音を含む) に応じた WirePlumber ルールを書き込みます。制御タイムアウトは 10 秒に
  引き上げられ (`virtio_snd.msg_timeout_ms=10000`)、マイク権限/起動で PipeWire が止まらないように
  します。

## Games (per-game profiles)

Steam アプリ ID ごとに保存されます:

- **Graphics**: Default (DXMT) / Vulkan / DXMT。
- **GPU identity**: Automatic / AMD Radeon RX 6800 XT / NVIDIA GeForce RTX 3070。ゲストは
  `STEAMAC_GPU_VENDOR=amd|nvidia` を書き込み、`steam-title-defaults` がそれを
  `DXVK_CONFIG`/`DXMT_CONFIG` の custom vendor/device/description 上書きに変換し、パッチ済み Venus
  ドライバーが選択された PCI identity をゲームに報告します。
- **Microphone**: チェックボックス。オフにすると `STEAMAC_DISABLE_MIC=1` が追加され、
  `steam-title-defaults` がそれを `PULSE_PROP_steamac_block_record=1` に変換し、PipeWire ルールがその
  ゲームにだけ `block-record-stream` を設定します。再生は有効のままです。
- **Launch options**: 空白区切りの `NAME=value` 語を `%command%` の前に置きます (任意のシェルではありません)。
  最大 256 文字。名前は `VKD3D_`、`DXVK_`、`PROTON_`、`WINE_`、`MESA_`、`RADV_`、`VK_`、`DXMT_`、
  `MTL_`、`STEAMAC_` で始まる必要があります。値には英数字と `_.,:;+-` を使用できます。重複時は最後の
  ものが優先されます。ルート/TOML の `steam-title-defaults` 組み込み設定はプロファイルに `env` が
  ない場合に適用されます。Steam 内でのユーザー編集が優先され、削除すると以前の起動オプションが
  復元されます。
- 組み込みのタイトルヘルパー: Dragon's Dogma 2 と PRAGMATA (機能検出で切り替わる VKD3D 上書き)、
  DOOM Eternal (`/usr/lib/steamac/doom-eternal` ランチャー + 任意のデバイス機能)。

プロファイルは `fx.progress` 経由でゲストに届きます (`profiles <base64 JSON>`、
`profiles-ok … applied|pending`)。ゲストは `~/.config/steamac/game-profiles.json` に保存し、必要に
応じて Steam の再起動を求めます。

## Shaders

- KosmicKrisp のコンパイル表示/進捗 (**Show indicator while shaders compile** をオフにすると
  「Compiling shaders…」カードを表示しません。General の同じ設定からも切り替えられます)、
  シェーダーキャッシュのサイズと使用量、1 ゲームまたはすべてのキャッシュの消去。
- **Compile shaders without stopping the game**: KosmicKrisp の非同期コンパイル (オフ時は
  `MESA_KK_ASYNC_DRAWS=0`)。

## Advanced

- VM リソース: vCPU、メモリ (既定は自動 = Mac RAM の半分、4–16 GiB)、GPU 予算の表示、
  **zram swap** (`swapMiB`、既定 0 = オフ、128 MiB–32768 MiB を 512 MiB 刻み)。有効時はカーネルの
  LZ4 zram バックエンドを使用します。
- SSH (ディスクごとに生成されるパスワード、ポート)、ネットワーク、LAN Remote Play、ディスクイメージ、
  Create New Disk…、Grow Disk…、Shrink Disk…、Reclaim Disk Space…、
  **Update rootfs…** (フォークの `debian-rootfs.img.gz` をダウンロードし、home を保持したまま p1 を
  再イメージ。SteamOS 起動中なら再起動、未起動ならその場で更新)、共有フォルダー/マウントポイント/Steam ライブラリ。
- Steam クライアント: Deck stable / Deck beta / Frame。[ランチャーの使い方](using.md#steam-クライアント)を参照。
- **Allow DXMT**: ホストの wmtr/DXMT グラフィックス経路 (既定オン)。オフでは Vulkan/DXVK を使用。
- WMTR エグゼキューターライブラリ、**Experimental game support (EAC / FEX-EAC)** は `steamac.fex_eac=1`
  を渡し、インストール済みの `steam-fex-eac` ヘルパーを実行してパッチ済み FEX のビルド済みペイロードをインストールします
  (先に Proton Experimental と Proton EasyAntiCheat Runtime をインストールしてください)。
- VM RAM/GPU: KosmicKrisp は GPU 予算を Venus の device-local ヒープとして通知し、Steam/Proton の VRAM
  報告は `steamac.gpu_mib=` に従います。Free page reporting は解放されたゲストページを macOS に返し、
  キャッシュ回収はゲームが動いておらず SteamOS の準備ができている間にキャッシュを落とします
  (メモリプレッシャー時、ゲーム終了後に Mac の圧縮メモリが多い/空きが少ない/ページキャッシュが
  1GiB 以上の場合、およびアイドル中も 1GiB 以上のページキャッシュを定期確認)
  (`--no-free-page-replace`、`--no-memory-reclaim` で無効化)。

### ゲスト内のヘルパーコマンド

- `steamac-ge-proton` — 最新の GE-Proton リリースを `~/.local/share/Steam/compatibilitytools.d` に
  ダウンロード。
- `/usr/lib/steamac/steam-fex-eac status` — EAC/FEX-EAC ランタイムの状態を確認。`/usr/lib/steamac/steam-fex-eac` は
  `fex-eac/prebuilt.tar.gz` と `install-fex-tool.sh` を使ってビルド済みペイロードをインストール/復元します。
- `steam-title-defaults`、`steam-compat-default`、`steam-gfx-path`、`steam-idle-screensaver` は
  Steam 起動前に `steamac-steam` から毎回自動実行されます。
