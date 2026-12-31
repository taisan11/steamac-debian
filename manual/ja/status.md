# ステータスと制限事項

[English](../status.md) · [Русский](../ru/status.md) · [简体中文](../zh/status.md) · **日本語**

← [マニュアル](README.md)

## ステータス

**動作済み / このフォークのビルドとテストで検証済み**

- このフォークは Debian trixie minimal ゲストをビルドして公開します: 最小化された Linux 7.2.9 `Image`
  (`CONFIG_MODULES=n`)、`debian-rootfs.img` (Mesa Venus/zink、DXMT ペイロード、ゲストヘルパー、ビルド
  ツールを含む ext4 rootfs)、およびスパース GPT ディスク (`p1 rootfs` + `p2 home`)。
- ゲストカーネル設定チェックに合格します (234 チェック)。カーネルには zram LZ4 バックエンド/既定、
  LRU generation、以前の virtio/Tso/ALSA/VRR/アイドルポーリングのパッチが含まれます。
- macOS ホストアプリは KosmicKrisp (MoltenVK は削除)、libkrun、virglrenderer、DXMT/wmtr、Swift
  ランチャーでビルドされます。ad-hoc DMG はホストワークフローでビルドされ、GitHub Release に
  添付されます。
- ゲストヘルパーのテストスイートはローカルで合格します: `audio-layout`、`steam-title-defaults`
  (17 テスト)、`steam-compat-default` (19 テスト)、`mac-clock-format` (6 テスト)、さらにシェル/Python
  構文チェックと `guest/progress-agent` の `cargo check`。
- ランチャーの Swift ビルドと `--selftest-settings` 系のセルフチェックには新しいフレーム上限のセルフ
  チェックが含まれます。Python ヘルパーとリリース成果物は CI で検証されます。

**実験的 / 実行時の検証が必要**

- **新しい表示経路の変更**: ダブルバッファーの非同期 scanout アップロード、不透明な DXMT レイヤー下での
  scanout スキップとキャッチアップ、`DisplayBackend.readyGeneration`。
- **DXMT ホストフレーム上限 / バックグラウンドのフレーム制限** (`FrameCap.swift`、
  `wmtr_host.m` の `presentDrawable:afterMinimumDuration:`) と **render scale** (25–100%)。
- **ステレオ独立クロックの音声レイアウト**と PipeWire の `block-record-stream` によるゲーム別マイク
  無効化 (スクリプトテストは合格。ゲスト音声のエンドツーエンド確認には VM 実行が必要)。
- **ゲーム別 GPU identity** と DOOM Eternal ヘルパー: Mesa パッチ 0009/0010 は含まれていますが、
  Debian Mesa にビルドしてゲーム内で検証する必要があります。
- **EAC / FEX-EAC**: `steam-fex-eac`、`eac-launch`、`fex-eac/` のビルド/インストールスクリプト、
  `steamac-fex-build.service` ユニットは StonkGuy/steamac から適応したものです。ゲスト内でのパッチ済み
  FEX のビルドと、EAC 保護ゲーム (例: VRChat) の起動はこのフォークで検証されていません。
  EAC/FEX 経路には Steam に Proton Experimental と Proton EasyAntiCheat Runtime がインストールされて
  いる必要があります。
- **GE-Proton ヘルパー** (`steamac-ge-proton`): Python 構文はチェック済みですが、ダウンロード/インストール
  の流れは現在の GitHub リリース成果物に対してエンドツーエンドでは検証されていません。
- **zram LZ4 + sysctl/THP チューニング**: カーネル設定とスクリプトのインストールはチェック済みですが、
  Debian VM 上での実行時の swap/zram の動作はテストすべきです。
- **VR**: このフォークでは未実装です。`host/vrhost/include/vrlink.h` と
  `guest/vr/include/steamac_vr_guest.h` のみが存在し、VR ホスト、ゲストランタイム、Proton の `vrclient`
  パッチ、ペイロード、UI はありません。VR ゲームと SteamVR は未対応です。

## 制限事項

- **KosmicKrisp のみ、macOS 27+**: MoltenVK は削除されました。ランチャーとゲストは macOS 27 以降の Mac が
  必要です (古い macOS でのホストビルドは、開発用に明示的に上書きしない限り拒否されます)。
- **Desktop Mode なし**: Plasma や一般的なデスクトップセッションはありません。ゲストは `gamescope`
  (DRM バックエンド、`--steam` 統合) と Xwayland の下で Steam Big Picture を実行します。レガシーな
  `sway` セッションは `steamac.session=sway` のフォールバックにすぎません。
- **Gamescope ランタイム**: `trixie-backports` contrib の gamescope 3.16.22 arm64 パッケージと Debian の
  セッション配線はスクリプトテストとイメージビルドでカバーされていますが、Big Picture セッション全体、
  オーバーレイ、DXMT と gamescope の組み合わせはまだ Mac 上でのエンドツーエンド検証が必要です。
- **DXMT のセキュリティ**: DXMT/wmtr が有効な間 (既定)、ゲストのプログラムは Mac 上の VM プロセス内で
  あなたのユーザー権限でコードを実行できます。VM のセキュリティ境界ではないため、信頼できるゲスト
  ソフトウェアでのみ使用してください。DXMT には互換性の不足 (例: stream output なし) があり、初回利用時に
  シェーダーコンパイルが発生します。
- **アンチチート**: VM をブロックするほとんどのアンチチートシステムは動作しません。ARM64 の EAC は
  実験的で、パッチ済み FEX 互換ツールに依存します。その他のカーネルレベルアンチチートは未対応です。
- **D3D12 / シェーダーモデル**: Metal 上の vkd3d-proton は Apple GPU の機能に制限されます (例:
  シェーダーモデルは通常 6.0、6.6 は組み込みタイトル既定値などの明示的な上書き経由のみ。ネイティブの
  Vulkan スパース 3D テクスチャはなし)。初回のシェーダーコンパイルでスタッターが発生します。
- **音声**: virtio-snd → CoreAudio。チャンネルマップは起動ごとに固定で、CoreAudio がスピーカーレイアウト
  を報告した場合は最大 12 チャンネルまで公開されます。Dolby Atmos エンコーディングはありません。
  5.1.2 は上流の作業で実機テスト済み、7.1.4 はマッピングテストのみです。
- **共有フォルダー**: virtio-fs はゲストを共有ディレクトリに閉じ込めません。ゲストの root は Mac ユーザーが
  読めるファイルにアクセスできます。必要ないときは共有をオフにしてください。
- **更新は手動のみ**: Sparkle 自動アップデーターはなく、ゲスト rootfs の更新は Settings → Advanced →
  **Update rootfs…** による手動更新です (p1 を再イメージ、home は保持)。クラッシュレポート、Sentry、
  ゲーム統計、自動アップデート確認はありません。**Report a Problem** はローカルフォルダーを保存します。
- **VR**: 未対応 (上記参照)。
- **CI でビルドされたすべてが起動テスト済みではありません**: CI は成果物のビルドとホスト側チェックを
  行います。新しい Debian ディスクのエンドツーエンド確認や実験的ヘルパーの検証には、VM を起動して
  該当のゲーム/シナリオを実行する必要があります。
