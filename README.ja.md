<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
<a href="https://github.com/fxgl/steamac">steamac</a> のフォーク: Apple Silicon 上の軽量 VM で、
最小構成の Debian trixie ゲストを起動し、Valve の ARM64 Steam クライアントを <code>gamescope</code>
DRM セッションの下で Steam Big Picture として直接起動します。ホスト GPU は KosmicKrisp (Metal 4) 専用です。
</p>

<p align="center">
<a href="manual/ja/README.md">マニュアル</a> · <a href="manual/README.md">Manual (English)</a>
</p>

## 上流からの変更点

- **KosmicKrisp 専用**: MoltenVK を削除。Apple Silicon の **macOS 27 以降**が必要です。
- **Debian ゲスト・Big Picture のみ**: Debian trixie minimal を単一の rootfs + home GPT ディスク (ext4) で運用。
  Desktop Mode、Plasma、A/B スロット、initramfs はありません。`gamescope` DRM セッション
  (`trixie-backports` contrib の 3.16.22) が `--steam` 統合付きで Steam Big Picture を実行します。
  SteamOS はランチャーの Start ウィンドウで **Start SteamOS** を押した後にのみ起動します。
- **DXMT が既定**: Windows ゲームは既定で DXMT (D3D11/10 を Metal へ直接変換) を使用し、ゲーム別プロファイルで
  Vulkan を選択できます。ホスト実行系は `wmtr` (`libwmtr_host.dylib`)、DXMT はゲストペイロードに同梱です。
- **軽量なホストとカーネル**: クラッシュレポート (Sentry)、問題レポート、Moonlight ストリーミング、GPTK、ゲーム統計、
  Sparkle/自動更新はありません。ゲストカーネルは 7.2.9 の最小構成で、`CONFIG_MODULES=n`、Frame/SteamOS 専用
  ドライバーや未使用ファイルシステムを除去しています。
- **ホスト表示パスの改善**: ダブルバッファ scanout とメインスレッド外でのアップロード待ち、DXMT ゲームレイヤーが
  画面を覆っている間の scanout アップロード省略、MetalFX super resolution / 2× frame generation、render scale
  (25–100%)、DXMT のフレームレート上限 (前景/背景/非表示)、リフレッシュレート等の設定を追加。
- **ゲスト統合**: Mac のタイムゾーンと 12/24 時間形式が常にゲストへ渡されます。Mac のキーボード レイアウト
  (日本語 JIS の記号を含む) も SteamOS の Xwayland に反映され、入力ソースの切り替えに追従します。SteamOS 内で
  開かれた http(s) リンクは Mac の既定ブラウザへ渡されます。Noto CJK / Noto / Noto Color Emoji フォントを同梱します。
- **互換性ヘルパー**:
  - ゲーム別 GPU identity (`STEAMAC_GPU_VENDOR=amd|nvidia`、Mesa Venus パッチ) とゲーム別マイク無効化;
  - DOOM Eternal ランチャーラッパーと `steam-title-defaults` フック;
  - zram swap 設定 (既定 0、カーネルは LZ4)、sysctl/THP チューニング;
  - EAC/FEX-EAC ビルド済みランタイムヘルパー (`steam-fex-eac`、`eac-launch`、`fex-eac/` インストールスクリプト) と Experimental game support;
  - ゲスト内 GE-Proton インストーラー `steamac-ge-proton`。
- **ゲストコンポーネントを GitHub から取得**: `Image`、`debian-rootfs.img`、`gvproxy` はアプリ/DMG に同梱せず、
  フォークの GitHub Release から SHA-256 検証付きで
  `~/Library/Application Support/es.fxgam.steamac/guest-assets` にダウンロードします。
  `debian-rootfs.img` は OS のインストール/再イメージ時だけ取得し、ディスク作成・更新後に破棄します。

## 動作要件

- Apple Silicon 搭載 Mac、macOS 27 以降
- Steam アカウント
- ソースからビルドする場合: Xcode、Homebrew、Rust、Docker または Apple `container` (ゲストイメージ作成用)

## ヘルパーコマンド (Debian ゲスト内)

- `steamac-ge-proton` — 最新の GE-Proton をダウンロードし、Steam の `compatibilitytools.d` に展開します。
- `/usr/lib/steamac/steam-fex-eac status` / `/usr/lib/steamac/steam-fex-eac` — **Settings → Advanced → Experimental game support** を有効にしたときの
  パッチ済み FEX のビルド済みランタイムをインストール、またはその状態を確認します。ペイロードは GitHub Actions でビルドされ
  rootfs に同梱されています。ゲストに FEX をビルドするためのツールチェーンは含まれません。
- `steam-title-defaults`、`steam-dxmt-tool`、`steam-compat-default`、`steam-gfx-path`、`steam-profiles-wait` は
  Steam 起動前に自動実行されます。

## ドキュメント

- [マニュアル](manual/ja/README.md) ([English](manual/README.md))
- [ソースからのビルド](manual/ja/building.md)
- [設定](manual/ja/settings.md)
- [仕組み](manual/ja/architecture.md)
- [ステータスと制限事項](manual/ja/status.md)


## クレジットとライセンス

FX Steam Launcher (Apache-2.0、© 2026 FX GAMES FZ LLC) のフォークです。ゲストヘルパーと Mesa パッチの一部は
公開されている StonkGuy/steamac、r-fallingstar/steamac-lite、Ralsei-x64/Stella の各フォークを参考・翻案しています。
`NOTICE`、`LICENSE`、`manual/ja/architecture.md` を参照してください。
Steam / SteamOS / Steam Deck / Steam Frame は Valve Corporation の商標です。Valve とは無関係です。
