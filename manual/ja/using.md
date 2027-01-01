# ランチャーの使い方

[English](../using.md) · **日本語**

← [マニュアル](README.md)

## FX Steam Launcher.app

`host/launcher/build.sh` (または `./build.sh host`) が `work/out/FX Steam Launcher.app` と
`work/out/steamac-vm` をビルドします。アプリバンドルには `libkrun`、`libvirglrenderer`、
`libvulkan_kosmickrisp`、`libepoxy`、`libwmtr_host` / shader store (ビルド時)、さらに
`libsteamac_voucher_guard.dylib`、ライセンス、アイコン、コンパイル済みローカライズが含まれます。
ゲストコンポーネント (`Image`、`debian-rootfs.img`、`gvproxy`) は**同梱されません**:
アプリはフォークの GitHub Releases から SHA-256 検証付きで
`~/Library/Application Support/es.fxgam.steamac/guest-assets` にダウンロードします (rootfs イメージは
ディスクの作成または再イメージ時のみ取得されます)。

アプリは CI リリースでは ad-hoc 署名され (ローカルビルドでは Keychain に見つかった唯一の Developer ID
Application 証明書で署名)、`/Applications` へ移動できます。

起動すると、アプリは **Start SteamOS** を備えた小さなウィンドウを開きます。SteamOS は Start を押した後にのみ
起動します。ウィンドウには **Settings…** と **Quit FX Steam Launcher** もあります。ディスクなしで起動すると、
セットアップアシスタントが **Create New Disk…** または **Use an Existing Disk** を提示します。
ディスクは p1 `rootfs` (ext4、Debian trixie minimal) と p2 `home` (ext4、初回起動時に拡張) を持つ
スパース GPT イメージです。Settings → Advanced で現在のイメージを確認し、作成、拡張、縮小、容量
回収を行えます。また **Update rootfs…** (最新リリースの rootfs で p1 を再イメージしつつ `/home` を保持。
SteamOS 起動中ならシャットダウンして更新後に再起動、未起動なら Start ウィンドウの Settings からそのまま
更新でき、次に Start SteamOS を押したとき更新後の rootfs で起動します) もあります。ディスクイメージとアプリを削除すれば
すべて削除されます。このフォークは Mac のパーティションテーブルを変更しません。

診断: ゲストコンソールとランチャーログは
`~/Library/Logs/es.fxgam.steamac/steamac-vm.log` にあります。SIGUSR1 で現在のフレームをダンプします。

SteamOS 内のブラウザー要求 (`xdg-open` / `steamac-open-url` による http/https リンク) は `fx.url` 経由で
Mac へ転送され、Mac の既定ブラウザで開きます。

## ゲスト内のヘルパーコマンド (SSH またはゲストコンソール経由)

- `steamac-ge-proton` — 最新の GE-Proton リリースを GitHub から取得し
  `~/.local/share/Steam/compatibilitytools.d` に展開します。
- `/usr/lib/steamac/steam-fex-eac status` — EAC/FEX-EAC ランタイムの状態を表示します。**Experimental game support** が
  有効な場合、ランチャーは rootfs に同梱された `/usr/lib/steamac/fex-eac/prebuilt.tar.gz` の
  パッチ済み FEX のビルド済みペイロードを展開してインストールし、VRChat の起動オプションを `eac-launch` に設定し、
  Steam 実行中に FEX ツールが更新されても `steamac-fex-watch.service` がパッチ版を戻します。
  有効にする前に Steam で Proton Experimental と Proton EasyAntiCheat Runtime をインストールしてください。
  DXMT パスでは VRChat は x86-64 DXMT ツールを使います (ARM64EC ツールの Wine は EAC の x86-64 モジュールを
  ロードできないため、ARM64EC ツールは使いません)。
- `steam-title-defaults` はタイトル別の起動オプション (`Dragon's Dogma 2`、`PRAGMATA`、
  `DOOM Eternal`) と、ゲーム別の GPU identity/マイク用ヘルパーを表示/処理します。

## Steam クライアント

Settings → Advanced → Steam client (次回起動に反映) または `--steam-client frame|deck|deckbeta` で
クライアントを選択します。ランチャーはカーネルコマンドラインに `steamac.steam_client=…` を渡し、
`/usr/local/bin/steamac-steam` がブランチ (`steamdeck_stable`、`steamdeck_publicbeta`、または Frame の
`-deckard`) を選んで Valve の ARM64 Steam クライアントを起動します。既定は **Steam Deck client**
(`deck`) です。

- **Steam Deck client** (`deck`): `steamdeck_stable` の公開 ARM64 Deck クライアント。
- **Steam Deck client (beta)** (`deckbeta`): `steamdeck_publicbeta`。
- **Steam Frame client** (`frame`): `-deckard -steamos3 -gamepadui` 付きの Frame ベータ。

ブートストラップ (`steamac-steam-bootstrap`) は初回実行時に選択したクライアントのマニフェストを直接
ダウンロードし (クライアントごとに `~/.cache/steamac-client-<client>.zip` にキャッシュ)、SHA-256 を検証
します。後からクライアントを切り替えると、Steam 内で別のクライアントがダウンロードされます (進捗は
起動オーバーレイに表示)。Debian ゲストは systemd ユーザーユニット `steam.service` から Steam を起動します
(`gamescope-session.target` 内)。`steamac-steam` が
Steam 起動前に同じ開始前フック (`steam-profiles-wait`、`steam-share-library`、`steam-gfx-path`、`steam-fex-eac`、
`steam-shader-defaults`、`steam-idle-screensaver`、`mac-clock-format`、`steam-title-defaults`) を実行します。

## サインイン

Frame クライアントの VR サインイン画面は 2D の VM では使えません。記憶されているアカウントがない場合
(`config/loginusers.vdf` に `AllowAutoLogin "1"` がない)、ランチャーは画面からの QR/パスワードサインイン用に
公開 Deck クライアント (`steamdeck_stable`) を選択します。「Remember me」でサインインした後は、次回起動時に
選択したクライアントに戻ります。`client-update.steamstatic.com` にアクセスできない場合、サインインモードは
選択したクライアントにフォールバックします。

サインイン中の `connection_log.txt` にある `RecvMsgClientLogOnResponse() : 'Try another CM'` 行は、
アカウントがサインインされる前の通常の CM 再接続です。

## 言語

ランチャーは macOS の言語に追従します (英語、日本語)。ログと CLI 出力は英語のままです。文字列カタログは
`host/launcher/Localizable.xcstrings` と `InfoPlist.xcstrings` にあり、`host/launcher/l10n.py` が
同期/チェック/コンパイルを行います (リリースでは `check --strict`、翻訳者向けに `export`/`import`)。
