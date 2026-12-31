# クリップボードと共有フォルダー

[English](../clipboard-and-shared-folder.md) · [Русский](../ru/clipboard-and-shared-folder.md) · [简体中文](../zh/clipboard-and-shared-folder.md) · **日本語**

← [マニュアル](README.md)

## クリップボード

Settings → General → **Share clipboard with SteamOS** (既定オン、即時反映): Mac でコピーしたテキスト
(UTF-8) と PNG 画像を Debian ゲストで貼り付けられ (Steam のテキスト欄やゲーム内で Ctrl+V)、その逆も
可能です。上限はテキスト 1 MiB、画像 1 枚あたり 16 MiB で、それより大きい項目はログ行を出して
スキップされます。パスワードマネージャーが concealed または transient とマークした項目
(`org.nspasteboard.ConcealedType` / `TransientType`) は、**Include concealed (password manager) items**
がオンの場合を除き Mac に留まります。ランチャーはペーストボードの `changeCount` を、アプリがアクティブで
VM が動作している間のみ 0.5 秒タイマーで確認し、アクティブ化のたびにも 1 回確認します — バックグラウンド
時、サスペンド中、スリープ中は決して確認しません。ゲストからの画像は Mac では PNG + TIFF として
届きます。

転送: virtio-console ポート `fx.clipboard` でフレーム化されたバイナリメッセージ (`HELLO` / `STATE` /
`SET` (シーケンス番号付き) / `ACK`; `host/launcher/Sources/steamac-vm/Clipboard.swift`、
`guest/progress-agent/src/clipboard.rs`)。ゲストではユーザーサービス `fx-clipboard-agent.service`
(`fx-progress-agent clipboard`、`steamac-session` が起動) がゲストの Xwayland ディスプレイ上の
`CLIPBOARD` を所有・監視します (gamescope では `:0` の Steam / `:1` のゲーム、またはレガシーな sway の
Xwayland。XFixes、TARGETS、UTF8_STRING、text/plain;charset=utf-8、TEXT、STRING、
image/png、256 KiB 超は INCR)。エコー抑止は内容ベースなので、1 回のコピーは 1 回の転送になります。
ディスプレイが現れた時点の選択内容是 Mac には送られず、代わりに共有内容がそちらで提供されます。
`--control-fifo` には `chord KEYCODE ctrl` (例: `chord 9 ctrl` = ゲストで Ctrl+V) と
`set shareClipboard on|off` があります。

## 共有フォルダー

**Settings → Advanced → Shared folder** (次回起動) は、1 つの Mac フォルダーを `macshare` タグの
virtio-fs デバイスとして Debian ゲストに公開し、毎回の起動時に **Mount point in SteamOS**
(既定 `/home/steam/MacShare`) にマウントします。ファイルはその場で読み書きされ、コピーは行われません:
Mac に置いたゲームは Mac のディスク速度で読み込まれ、ゲストが書き込んだ内容はすぐ Mac に反映されます。
既定はオフ (フォルダー未選択) です。コマンドライン: `--share DIR`、`--share-mount PATH`、
`--no-share` (1 回の起動のみ)。

フォルダー共有時は **Use as a Steam library** が既定でオンです (次回起動)。ゲストは
**`<mount>/SteamLibrary/steamapps`** を作成し、Steam 起動前に `<mount>/SteamLibrary` を登録します。
「Add Drive」ダイアログは不要です。Steam のストレージ設定とインストール先選択では、**Mac Share** という
名前の 2 つ目のライブラリとして表示されます。`--share-library` / `--no-share-library` で 1 回の起動に限り
上書きでき、オフにしてもファイルは削除されず、登録済みのライブラリも削除されません。

登録は**ゲストのライブラリパスごとに 1 回**です。後で Steam 内で削除した場合は、別の共有を選択して
元に戻した後もその削除が尊重されます。マーカーは
`~/.local/share/Steam/config/steamac-share-library.json` (`config.vdf` の隣) です。削除済みパスを再び
自動登録するには、Steam を停止した状態でマーカーからそのパスを消してください。ゲストのマウントパスを
同じまま Mac のフォルダーだけを変更しても再登録はされません。

**ファイルシステム: APFS を推奨。** Proton は各ライブラリの `steamapps/compatdata` に Windows プレフィックスを
保存するため、書き込み可能なゲームファイルだけでなくシンボリックリンクが必要です。フックはマウントされた
共有上で `steam` としてシンボリックリンクの作成と追跡を試し、失敗した場合 (シンボリックリンクを持たない
exFAT を含む) は登録をスキップします。通常の大文字小文字を区別しない APFS 共有は Linux でも大文字小文字を
区別しません。大文字小文字のみが異なるファイル名を必要とするゲームには、大文字小文字を区別するボリュームか
VM 内部のライブラリが必要です。これは Mac/Windows の Steam ライブラリを Linux 用に変換するものでは
ありません。ゲスト用には別のフォルダーを使ってください。

実装: `steamac-share.service` が `/usr/local/bin/steamac-mount-share` を実行します
(`steamac.share=PATH` を読み取り、`/home/steam/` 配下であることを検証し、シンボリックリンクを拒否して
`virtiofs macshare` をマウント)。Steam 起動前に `steam-share-library` がファイルを触る前に
`findmnt -t virtiofs` で正確なマウントポイントを確認し、`steamapps/libraryfolders.vdf` と
`config/libraryfolders.vdf` を既存エントリを保持したままアトミックに編集します。ID とサイズは Steam が
自分で割り当てます。以前登録した共有が存在しない場合、Steam はエントリを保持しつつ
「Install folder … not mounted」とログに出します。共有は戻るまで使用できません。この場合フックは
一覧もマーカーも変更しません。外付けボリュームは VM 起動前に接続しておいてください。見つからない場合は
再接続して再起動してください。

ランチャーは `krun_fs_device_new` でデバイスを追加し、カーネルコマンドラインに `steamac.share=PATH` を
渡します。起動時にフォルダーが見つからない場合はログを出してスキップします (明示的な `--share` のときだけ
起動を拒否します)。設定の行には見つからない旨が赤で表示されます。

**セキュリティ。** libkrun のセキュリティモデルにより、virtio-fs はゲストを共有ディレクトリに閉じ込めません:
macOS ではルックアップが `..` をフィルタせず、ランチャーもサンドボックス化されていません。共有を設定すると、
ゲストの root は Mac ユーザーが読めるものは何でも読み、そのユーザーが書ける場所に書ける可能性があります。
信頼できるゲストとだけ共有し、不要なときは共有をオフにしてください。
