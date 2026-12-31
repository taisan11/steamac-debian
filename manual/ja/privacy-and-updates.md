# アップデートとプライバシー

[English](../privacy-and-updates.md) · [Русский](../ru/privacy-and-updates.md) · [简体中文](../zh/privacy-and-updates.md) · **日本語**

← [マニュアル](README.md)

## 送信されるもの

- **ランチャーによる自動アップロードは一切ありません。** クラッシュレポート (Sentry)、ゲーム統計、
  Sparkle 自動アップデーターはこのフォークから削除されています。
- **ゲストコンポーネント** (`Image`、`debian-rootfs.img`、`gvproxy`) は必要に応じて GitHub から
  ダウンロードされます: `Image.gz` と `debian-rootfs.img.gz` は `taisan11/steamac-debian` の最新の公開
  リリースから取得し、そのリリースの `SHA256SUMS` と照合して検証します。`gvproxy` は固定された
  上流の GitHub リリースから取得し、組み込みの SHA-256 と照合します。ファイルは
  `~/Library/Application Support/es.fxgam.steamac/guest-assets` にキャッシュされます。
- **root ファイルシステムの更新は手動です**: Settings → Advanced → Disk image → **Update rootfs…**
  がリリースの `debian-rootfs.img.gz` をダウンロードして検証し、`home` を残したままパーティション 1
  (`rootfs`) のみを再イメージします。キャッシュされた rootfs イメージはディスクの作成または再イメージ後に
  破棄されます。
- **Report a Problem** はレポートフォルダーをこの Mac に**ローカル保存**します。アップロードは行われません。
  共有したい場合は自分で GitHub Issue に添付してください ([問題の報告](report-a-problem.md) を参照)。
- ゲストの Steam クライアントとゲームは、通常の Steam インストールと同様に Valve のサービスや
  ゲームパブリッシャーと通信します。ゲスト内で `steamac-ge-proton` を実行すると GitHub にアクセスします。

## アップデート

- このフォークのランチャー自体には自動アップデート確認も appcast もありません。新しい DMG はフォークの
  GitHub Releases から手動でダウンロードしてください。
- ゲストのカーネル/rootfs の更新は GitHub Releases で配布され、**Update rootfs…** で適用します
  (または新しいディスクを作成します)。Debian ゲストはシングルスロットで、A/B OTA ロールバックは
  ありませんが、以前の rootfs イメージを保持しておけば手動でロールバックできます。
- Steam クライアントの更新、Proton のダウンロード、ゲームの更新は通常どおり Steam 内で行われます。
