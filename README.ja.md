<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
<a href="https://github.com/fxgl/steamac">steamac</a> のフォーク: Apple Silicon 上の軽量 VM で
Valve の ARM64 Steam クライアント(Steam Big Picture)を動かします。<br>
ゲストは Debian minimal(デスクトップ環境なし・シングル rootfs)予定。GPU は KosmicKrisp(Metal 4)専用。
</p>

<p align="center">
<a href="manual/README.md">マニュアル</a>
</p>

## 上流からの変更点

- **KosmicKrisp 専用**: MoltenVK を削除。**macOS 27 以降**が必要です。
- **DXMT をデフォルト有効化**: Windows ゲームは既定で DXMT(D3D11/10 を Metal へ直接変換)を使用。
  ゲーム別プロファイルで Vulkan / GPTK を選択できます。
- **Big Picture のみ**: デスクトップモードを削除。フルスクリーンの Steam セッション 1 つのみ。
- **クラッシュレポート・ゲーム統計なし**: アプリからは何もアップロードしません。
  **Help → Report a Problem…** はレポートフォルダーを Mac 内に保存するので、GitHub Issue に添付して送れます。
- **ゲスト OS(作業中)**: SteamOS の代わりに Debian trixie minimal。シングル rootfs + home、
  A/B スロットなし、initramfs なし。Steam Big Picture は軽量 Wayland コンポジタ(`sway`)で起動します。
- **ゲストコンポーネントを GitHub から取得**: `Image`、`debian-rootfs.img`、`gvproxy` は
  アプリ/DMG に同梱せず、フォークの GitHub Releases から SHA-256 検証付きで
  `~/Library/Application Support/es.fxgam.steamac/guest-assets` にダウンロードします。
  `debian-rootfs.img` は OS のインストール/再イメージ時だけ取得し、ディスク作成完了後に破棄します。

詳細なフェーズ計画はワークスペースの `PLAN.md` を参照してください。

## 動作要件

- Apple Silicon 搭載 Mac、macOS 27 以降
- Steam アカウント

## ライセンス

FX Steam Launcher(Apache-2.0、© 2026 FX GAMES FZ LLC)のフォークです。`LICENSE` と `NOTICE` を参照してください。
Steam / SteamOS / Steam Deck は Valve Corporation の商標です。Valve とは無関係です。
