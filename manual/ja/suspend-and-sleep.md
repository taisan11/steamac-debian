# サスペンドとスリープ

[English](../suspend-and-sleep.md) · [Русский](../ru/suspend-and-sleep.md) · [简体中文](../zh/suspend-and-sleep.md) · **日本語**

← [マニュアル](README.md)

## サスペンド

**方法:** Settings → General → “When closing the window” → **Suspend** — ウィンドウを閉じるとシャットダウン
ではなく VM をサスペンドします。または **FX Steam Launcher → Suspend** (Ctrl+Cmd+S、ゲストがキーボードを
持っていても有効) を使用します。`krun_vmm_handle_pause` (libkrun パッチ 0011) がすべての vCPU とゲスト音声を
停止し、ウィンドウは非表示になってメニューバーに ⏸ アイコンが表示されます: “SteamOS suspended”、
いつからか、使用メモリ量、**Resume**、**Shut Down SteamOS**。サスペンド中の VM は CPU を使用しません
(約 0%)。Mac はスリープできます。

**復帰:** Dock アイコンをクリックする、アプリを再起動する (Finder、`open`、`open -a`)、メニューバー
アイコンを使う、メニューから **Resume** を選ぶ、のいずれかです。ウィンドウが戻り (フルスクリーンだった
場合はその状態も含む)、マウスキャプチャが復元されます。「Resuming…」の進捗ピルは最初の新しいゲスト
フレームまで表示されます (ゲスト GPU が静止している Steam 画面などの場合は 0.5 秒、最大 2.5 秒)。
いずれかの仮想 CPU が復帰の準備に失敗した場合、不整合な時計で動かすのではなく VM を停止します。
保存されていない進行状況は失われるため、サスペンド前にゲームを保存してください。

**時計:** ゲストの単調時計は一時停止を認識しません (libkrun が QEMU と同様に仮想タイマーをずらす) —
ウォッチドッグは発火しません。復帰直後、`fx-clock-sync.service` が壁時計を設定します (ゲストレイヤーの
root サービスで、`fx-progress-agent clock-sync` を使用し、ポートが現れたときに udev が起動)。
ランチャーは自分の時刻を `time <unix_ns>` として virtio ポート `fx.clock` に書き込み、サービスは
CLOCK_REALTIME のみを調整します (`clock_adjtime(ADJ_SETOFFSET)`、進める方向のみで、1 秒を超えて
遅れている場合のみ)。調整後は timesyncd が自力で同期します。

**終了:** サスペンド中に Cmd+Q / Dock → Quit を実行すると「SteamOS is suspended」と確認され、
**Shut Down SteamOS** (ゲストを復帰させて通常どおりシャットダウン) か **Cancel** (サスペンドのまま) を
選びます。ログアウト、再起動、Mac のシャットダウンでは確認されません。

**制限:** 状態は FX Steam Launcher が動作している間のメモリにのみ存在し、ディスクには保存されません
(ゲストメモリとホスト GPU 状態 — virglrenderer、KosmicKrisp、Metal — はシリアライズされません)。
アプリの終了、アプリのクラッシュ、ログアウト、Mac のシャットダウンは通常の VM 停止となり、保存して
いないゲームの進行状況は失われます。サスペンド中もゲストメモリはすべて占有されたままです。長時間の
一時停止後、ゲストのネットワーク接続 (オンラインゲーム、ダウンロード) が切断され再接続する場合が
あります。

## ゲストのスリープ

Steam → Power → **Sleep**、Steam のアイドル自動スリープ (Settings → Power → “Sleep after”、既定 1 時間)、
およびゲスト内の `systemctl suspend` はゲストカーネルをスリープさせません (VM には s2idle を起こす
ものがありません)。ゲストレイヤーは `systemd-suspend.service` の `ExecStart` を
(`systemd-suspend-then-hibernate` / `systemd-hybrid-sleep` も同様。ハイバネーションは `sleep.conf.d` で
無効化) `fx-progress-agent sleep` に置き換えます: `system-sleep` フック (`pre`) を実行し、
`sleep <action> <token>` を virtio ポート `fx.sleep` に書き込んで応答を待ちます。ランチャーは VM を
サスペンドし (`krun_vmm_handle_pause`、サスペンド時と同じく CPU 約 0%、Mac はスリープ可能)、
ウィンドウは開いたままです: 「SteamOS is sleeping」カードがフレームに重なって表示されます。クリック、
キー入力、ゲームパッドのボタン、Dock アイコンのいずれかで起こします: `krun_vmm_handle_resume`、
`wake <token> <unix_ns>` がゲストに送られ、コマンドが壁時計を調整し (clock-sync と同様)、`post` フックを
実行して終了します — logind が PrepareForSleep(false) を送り、Steam が復帰します。「Waking up…」の
進捗ピルは最初のフレームまで表示されます。ゲストを起こしたクリックやキー入力はゲストには渡されません。

スリープ中にウィンドウを閉じると「When closing the window」に従います: Suspend はウィンドウを隠し
(その後の Resume でも起きます)、Shut Down / Cmd+Q はゲストを起こし、ゲストのスリープタスクが終わって
から (`awake <token>`、実行中は logind が電源ボタンを無視します) 電源ボタンを 1 回押します。ポートが
ない場合 (`--headless`、古いランチャー) は、ゲストのスリープはスリープせず失敗します。

`--control-fifo` でのテスト用: `close`、`suspend`、`resume` (スリープ中のゲストも起こす)、`reopen`、
`quit`、`wake` (Mac を起こすのと同様)、`quit-prompt shutdown|cancel|dump PNG`、
`status open|close|dump PNG|item TITLE`。
