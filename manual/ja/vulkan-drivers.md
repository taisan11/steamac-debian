# Vulkan ドライバー、DXMT、互換性

[English](../vulkan-drivers.md) · [Русский](../ru/vulkan-drivers.md) · [简体中文](../zh/vulkan-drivers.md) · **日本語**

← [マニュアル](README.md)

## グラフィックス経路

| 経路 | 使用する場合 | 仕組み |
|---|---|---|
| **DXMT** (Windows D3D11/10 の既定) | `Allow DXMT` は既定オン。ゲーム別プロファイルで DXMT を選択可能 | DXMT の `d3d11`/`dxgi`/`d3d10core` + `winemetal` が virtio-gpu (wmtr) 経由で Mac 上の VM プロセス内の `libwmtr_host.dylib` と通信し、Metal 上に直接 `CAMetalLayer` を提示する |
| **Vulkan → Venus → KosmicKrisp** | `Allow DXMT` オフ、またはゲーム別プロファイルで Vulkan を選択 | ゲストの Vulkan/DXVK/vkd3d-proton → Venus ICD → virglrenderer → KosmicKrisp (Metal 4 上の Mesa) |
| **GPTK / Neptune** (任意、実験的) | ゲーム別プロファイルで GPTK を選択 (または `--gptk PATH`)。Rosetta と Proton 11 ARM64 が必要 | Neptune/D3DMetal アダプター経由の Apple の `D3DMetal.framework` (ユーザーが用意) |

**KosmicKrisp は唯一のホスト Vulkan ドライバーです。** このフォークでは MoltenVK が削除されており、
`--vulkan-driver moltenvk` と旧ドライバーピッカーはサポートされません。ホストは macOS 27 以降が必要です。
KosmicKrisp は `host/kosmickrisp/` (Mesa 26.3.2 @ `959338a` とローカルパッチ) にあり、実行時に virglrenderer
が `VKR_VULKAN_DRIVER=@rpath/libvulkan_kosmickrisp.dylib` で読み込みます。起動オーバーレイには
`Venus → KosmicKrisp` とログ表示されます。

ホストは Metal を初期化する前に Metal のモジュールキャッシュが書き込み可能か確認します。書き込めない場合は
Metal を `~/Library/Caches/es.fxgam.steamac/metal-compiler` へリダイレクトし、その判断をログに出します。
失敗したホストパイプラインは、ゲストに `VK_NULL_HANDLE` を渡す代わりに virglrenderer 内のプレースホルダーに
なります (描画/ディスパッチはドロップされます)。

Mesa/KosmicKrisp のバージョンを切り替えると Venus パイプラインキャッシュの UUID が変わるため、更新後の
初回起動時にシェーダーキャッシュが再構築されます。

## DXMT の詳細

- DXMT は `host/dxmt/` に固定されたソースとパッチ、静的 LLVM 15、airconv、x86-64 および ARM64EC の
  両ペイロードからビルドされます (`guest/layer` が `/usr/lib/steamac/dxmt/` にインストールします)。
- Steam 起動前に、`steam-dxmt-tool` がインストール済みの Proton 上に薄い互換ツールを作成します:
  ARM64EC ペイロードを使う **Proton 11.0 (ARM64)** からの **SteamMac DXMT (ARM64EC)**、および
  x86-64 ペイロードを使う **Proton 10.0** からの **SteamMac DXMT (x86-64)**。ツールはインストール済み
  Proton へのシンボリックリンクを使うため、Proton の更新は自動的に反映されます。
- `steam-compat-default` は DXMT が許可されている場合、対象の Windows ゲームを対応する DXMT ツール
  (ARM64EC が利用可能ならそれ、なければ x86-64) に割り当てます。対象はインストール済みの Windows ゲーム
  (`libraryfolders.vdf`/`appcache`) で、ユーザーが Steam の互換ツールを選択したタイトルは除外されます。
  ワイルドカード `0` は使用されません。DXMT をオフにすると、次回の Steam 起動時にこれらの割り当てが
  削除されます。
- `steam-gfx-path` は古いレイヤーがその場で入れ替えた Proton ファイルを元に戻します。
- ネイティブ Vulkan と D3D12 (vkd3d-proton) は Venus のままです。DXMT は D3D11/D3D10 向けです
  (D3D9 は対象外)。DXMT には stream output などの互換性の不足があり、初回利用時の Metal シェーダー
  コンパイルが発生します。
- **セキュリティ:** DXMT が有効な場合、ゲストのプログラムは Mac 上の VM プロセス内であなたのユーザー
  権限でコードを実行できます。エグゼキューターと DXMT の raw-host-address プロトコルは VM のセキュリティ
  境界ではありません。信頼できるゲストソフトウェアでのみ有効にしてください。

`wmtr_host.m` はホスト側の DXMT フレーム上限も実装しています: Settings → Display →
**Game frame rate limit** が設定されている場合 (またはバックグラウンドのフレーム制限が働く場合)、
`steamac_game_present_interval` が DXMT の presented に `presentDrawable:afterMinimumDuration:` として
渡されます。

## ゲーム別 GPU identity

Settings → Games (ゲーム別プロファイル) → **GPU identity** は `STEAMAC_GPU_VENDOR=amd|nvidia` を
プロファイルの起動環境に書き込みます。Steam 起動前に `steam-title-defaults` がそれを `DXVK_CONFIG` と
`DXMT_CONFIG` のエントリに変換します:

- `amd`: `dxgi.customVendorId=1002;dxgi.customDeviceId=73bf;dxgi.customDeviceDesc="AMD Radeon RX 6800 XT"`
- `nvidia`: `dxgi.customVendorId=10de;dxgi.customDeviceId=2484;dxgi.customDeviceDesc="NVIDIA GeForce RTX 3070"`

Venus ゲストドライバーのパッチ `guest/mesa/patches/0009-venus-per-game-gpu-identity.patch` はさらに、
プロセスに `STEAMAC_GPU_VENDOR` が設定されているとき、Vulkan 物理デバイスがその PCI vendor/device/name を
報告するようにします (アダプター照合用に基盤デバイスの UUID は保持されます)。Mesa パッチを変更した後は
Debian Mesa を再ビルドしてください (`scripts/debian/build-mesa.sh`)。

## DOOM Eternal と title defaults

- パッチ `guest/mesa/patches/0010-venus-DOOM-Eternal-optional-device-features.patch` は DOOM Eternal の
  任意デバイス機能要求を Venus 上で正規化します。
- `/usr/lib/steamac/doom-eternal` は任意の idTech ランチャーではなく `DOOMEternalx64vk.exe` を直接起動し、
  `STEAMAC_GPU_VENDOR=amd` を既定にし、`VN_PERF=no_async_set_alloc` を設定してホストがフレームプールの
  サンプラー割り当てを扱えるようにします。`steam-title-defaults` はユーザー編集を保持しつつ、このラッパーを
  DOOM Eternal (782330) の起動オプションとしてインストールします。
- `steam-title-defaults` は Dragon's Dogma 2 と PRAGMATA 向けの組み込み VKD3D 起動オプション既定値も
  保持し、Venus デバイスが通知する機能に応じて切り替えます。

## 任意の GPTK (D3DMetal)

`host/virglrenderer` には Neptune/D3DMetal アダプターが含まれます (`./build.sh d3dmetal` でビルド。
ユーザー自身のインストールにある `D3DMetal.framework` が必要で、再配布されません)。ゲームごとに GPTK
プロファイルまたは `--gptk PATH` で有効になります。Rosetta と Proton 11 ARM64 が必要です。切り替えは
[設定](settings.md) を参照してください。

## 既知のグラフィックス制限

- D3D12 のフィーチャーレベルは KosmicKrisp (vkd3d-proton) では通常 12_0 です。SM は通常 6.0 で、それを
  確認するタイトル向けに `VKD3D_SHADER_MODEL=6_6` などの明示的な上書きが使えます。Apple GPU では
  非正規化数が保持されないため、SM 6.2+ はネイティブには提供できません。
- Metal ではスパース 3D テクスチャが利用できず、一部のタイルリソースの挙動も異なります。
- `logicOp` は利用できず、zink が警告を出します。
- このフォークでは VR は未対応です (VR ホスト/ランタイム/Proton の `vrclient` 統合はまだありません)。
