# アップデートとプライバシー

← [マニュアル](README.md)

## 送信されるもの

- **自動でアップロードされるものはありません。** このフォークではクラッシュレポート、ゲーム統計、自動アップデート確認を削除しました。
- **rootfs の更新** は手動です: Settings → Advanced → Disk image の **Update rootfs…** を押すと、
  このフォークの GitHub Release から最新のゲストイメージをダウンロードします。
- **Report a Problem** はレポートフォルダーをローカルに保存します([問題の報告](report-a-problem.md)を参照)。
  GitHub Issue に添付するかどうかはあなたが選べます。
- ゲストの Steam クライアントとゲームは、通常の Steam と同様に Valve のサービスと通信します。
