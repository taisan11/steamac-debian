# コントローラー

[English](../controllers.md) · [Русский](../ru/controllers.md) · [简体中文](../zh/controllers.md) · **日本語**

← [マニュアル](README.md)

macOS の GameController フレームワークが対応するコントローラー (Xbox、DualSense、DualShock 4、MFi、…) は
どれでも Debian ゲストのゲームパッドを操作します: 最初に接続したもの、または Settings → Controls → Controller
で選んだものがプレイヤー 1 になり、以降のものはプレイヤー 2–4 になります (後述の「複数のコントローラー」)。
パッドは virtio-input デバイスではありません: ランチャーが virtio-console ポート `fx.pad` でゲストの root
サービス `fx-pad.service` (`fx-progress-agent pad`、ポートが現れたときに udev が起動) に送り、サービスが
uinput で作成します。そのため VM の動作中は Mac に追従します: コントローラーが接続すると現れ (Steam は
“Controller Connected” と表示)、コントローラーがなくなると消え、それに合わせて種類も変わります。
Settings → Controls → Controller → **Appears in SteamOS as**
(`--pad auto|xbox360|dualsense|dualshock4|steamcontroller` で 1 回の実行に限り指定):

- **Automatic** (既定): 操作しているコントローラーと同じ種類 — DualSense (または Edge) → DualSense、
  DualShock 4 → DualShock 4、それ以外 → Xbox 360 コントローラー。Steam Controller はそれ自身として
  ゲストへ渡されます (後述の「Steam Controller パススルー」);
- **Xbox 360 controller**: カーネルの `xpad` ドライバーが公開するもの (`045e:028e`);
- **DualSense** / **DualShock 4**: USB パッドに対して `hid-playstation` / `hid-sony` が公開するもの
  (`054c:0ce6` / `054c:09cc`、バージョン `0x8111`、フェイスボタンは位置で対応、アナログトリガーに加えて
  デジタルの L2/R2)。Steam の SDL はこれを PS5 / PS4 コントローラーとして対応付け、PlayStation の
  グリフを表示します;
- **Steam Controller**: Steam Controller はそれ自身としてゲストへ渡され、それ以外のコントローラーは
  Xbox 360 コントローラーを操作します。

**ホーム / PS ボタンの診断。** ランチャーは macOS にこのボタンをゲストへ任せるよう要求しますが、macOS が
その設定を上書きする場合があります。USB では動作するのに Bluetooth では動作しない場合は、
Settings → Controls → Controller のライブ **Home** インジケーターを比較し、各接続でボタンを押して離して
ください。ランチャーログには GameController が Home を公開しているか、その
システムジェスチャーの割り当て、ボタンとプロファイルのコールバック、および Home イベントがゲストのパッド
ポートへキューされたかが記録されます。`pad state` には現在の Home 状態が含まれます。これにより、
Bluetooth の失敗を DualSense パススルーの問題と決めつけずに (DualShock 4 は仮想パッドを使います)、
ホスト側の入力処理とゲストへの配送を切り分けられます。`pad state` には、パッシブな HID インベントリー
(ID、名前、トランスポート、使用法、各デバイスがルーティングされる/されない理由。除外されたデバイスは
決して開かれず、Input Monitoring も要求されません) と、最新の DualSense スティック、生のモーション
センサー、タッチのスナップショットとその経過時間も含まれます (STEAMAC-8R/8V)。

**ランブル。** パッドは実際のドライバーと同様に `FF_RUMBLE` を持つため、SDL と Steam がランブルさせます
— ゲームは Steam Input 経由で Steam の仮想 Xbox パッドを通じて届きます。uinput は再生をユーザー空間の
ドライバーに任せます: `fx-pad` はカーネルの ff-memless ルール (delay、length、repetitions、再アップロード、
エフェクトの合算) を実装し、合成されたレベル `rumble <strong> <weak>` をランチャーへ送り、ランチャーが
GameController のハプティクスで再生します: 強いモーターは左グリップ、弱いモーターは右 (別々のグリップの
ないコントローラーでは両方同じレベル)。VM が一時停止中は何も再生しません。ポートプロトコル:
`guest/progress-agent/src/pad.rs`。タッチパッド、ジャイロ、ライトバー、アダプティブトリガーは実コントローラーの
HID 機能で、この evdev デバイスには含まれません。

**DualSense パススルー。** DualSense (または Edge) がパッドを操作し、それが DualSense として現れる場合、
Settings → Controls → Controller → **Pass a DualSense through** (既定オン、即時反映) により、uinput
パッドの代わりにコントローラー自体がゲストへ渡されます。ランチャーはそれを生の HID デバイスとして開き
(IOHIDManager、ただし奪取はせず: GameController は引き続き選択し、スリープ中のゲストを起こします)、
`fx-pad` が `/dev/uhid` で再作成します: 同じレポートディスクリプター、vendor/product、USB または
Bluetooth のバス。ゲストの `hid-playstation` ドライバーは接続されたコントローラーとしてバインドし
(ゲームパッド、タッチパッド、モーションセンサー、ライトバーとプレイヤー LED、ミュート LED)、Steam は
`/dev/hidraw*` 上で独自の HIDAPI DualSense ドライバーを使うため、Steam Input はタッチパッド、ジャイロ、
ミュートボタンを取得し、ランブル、ライトバー、アダプティブトリガーを自分で制御します。入力レポートは
そのままゲストへ送られ (`hid-input`)、出力レポート、GET_REPORT、SET_REPORT はコントローラーへ戻ります
(`hid-output`、`hid-get` / `hid-get-reply`、`hid-set` / `hid-set-reply`、先頭がレポート ID の 16 進数)。
ゲストが追いつかない間は古い入力レポートがキューに溜まらず破棄されます: 各レポートが状態全体を含むからです。
A/B 入れ替えとスティックのデッドゾーンはパススルーされたコントローラーには適用されません。GameController は
コントローラーがどの HID デバイスかを示しません: 複数の DualSense が接続されている場合、最初に見つかった
ものがパススルーされます。`caps hid` を持たない古いゲストレイヤーには引き続き uinput パッドが渡されます。

**汎用 HID ジョイスティックとゲームパッド。** **Automatic** は、GameController が公開しない Generic Desktop
(使用法ページ 1) の Joystick (4) と Game Pad (5) デバイスもそのままパススルーします: 例えば DJI FPV
Remote Controller 2 (`2ca3:1020`) や Spektrum SLT6 (`35cf:04fb`)。既存の raw-HID/uhid 経路がディスクリプター、
ID、レポートを保持し、ゲストの `hid-generic`、SDL、Steam がレイアウトとキャリブレーションを扱います。
これは Xbox エミュレーションではありません: デバイスの設定は Steam/Steam Input で行い、ランチャーの
ライブ GameController 入力テスト、A/B 入れ替え、デッドゾーンは使いません。`caps hid` を持つ現行のゲスト
レイヤーが必要です。マルチ軸コントローラー (8)、例えば SpaceMouse は、既定では意図的に一致させません。

各デバイスは HID をサポートするゲストサービスを持つ、空いている最小の使用可能プレイヤーを取ります。
GameController と Steam Controller と 4 プレイヤーを共有します (プレイヤー 2–4 には
**Virtual controller** を 2–4 にしてください)。空いている間はプレイヤーを保持しますが、GameController の
コントローラーに譲って次の空きプレイヤーへ移り、空きがなければ待機します。BLE Steam Controller の予約は
粘着的で、追い出されません。汎用デバイスは `caps hid` のない古いゲストではプレイヤーを予約できず、
一時停止中の VM を起こせません。**Virtual controller** を Off にする (`--gamepads 0` / `--no-gamepad`)、または明示的な
**Appears in SteamOS as** の種類を選ぶと、汎用ディスカバリーとパススルーを止められます。`pad state` は
各汎用コントローラーの名前、VID/PID、レジストリ ID、予約されたプレイヤーを一覧します。

重複入力を避けるため、汎用 HID が GameController 所有とみなされるのは、`GCController.supportsHIDDevice` が
true (HID レジストリ ID ごとにキャッシュ) **かつ** 公開された `GCController.controllers()` のエントリが
`vendorName` または `productCategory` で HID の製品名、メーカー名、または「メーカー名 製品名」に大文字
小文字を無視し空白をまとめて完全一致する場合だけです。公開されたコントローラーと HID を結ぶリンクはなく、
これは名前の一致であり VID/PID の推測ではありません。対応デバイスは非同期の公開を待つため、検出後
**2 秒** は開かれずに待機します。一致するコントローラーがなければ汎用 HID としてパススルーされます
(macOS が対応を広告している場合でも DJI C5 を含みます)。後から一致する GC 接続があるとプレイヤー割り当て前に
汎用経路を解放し、切断すると HID デバイスを再提示します。待機、採用、GC 所有によるスキップ/解放は
それぞれ遷移ごとに VID:PID と製品名付きで 1 回ログに記録されます。DualSense と Valve デバイスは既存の
経路のままです。ディスカバリーは独立デバイスの IOHIDManager を使います: マッチングは無関係なデバイスを
開かず、Input Monitoring も要求しません。通常のジョイスティック/ゲームパッドのコレクションにはその権限は
不要です。キーボード/マウス/トラックパッドのコレクションを含む複合コントローラーが接続されている場合は
必要になることがあり、権限を要求できるのは採用されたコントローラーを開くときだけです。Apple はそれらの
コレクションを [IOHIDDevice](https://github.com/apple-oss-distributions/IOHIDFamily/blob/main/IOHIDFamily/IOHIDDevice.cpp)
で定義しており、[device plugin](https://github.com/apple-oss-distributions/IOHIDFamily/blob/main/IOHIDLib/IOHIDDeviceClass.m)
は使用法の一致時ではなく開くときにアクセスを要求します。

**Steam Controller パススルー。** **Appears in SteamOS as** が Automatic または Steam Controller の場合、
Steam Controller (2026) は同じ uhid 経路でそれ自身としてゲストへ渡されるため、Steam は独自のドライバーで
トラックパッド、ジャイロ、背面ボタン、ハプティクスを制御します。単独ではプレイヤー 1 です。
**Virtual controller** が 2 以上の場合、別のコントローラー (例: プレイヤー 1 の DualSense) の隣にある
Steam Controller は破棄されず次の空きプレイヤーになります:
- Mac に Bluetooth LE で接続 (`28de:1303`): 固有の ID と Bluetooth バスでパススルーされます。
  GameController には表示されないため GameController コントローラーは不要で、スリープ中のゲストを
  起こすことはできません (VM の一時停止中は HID 入力が破棄されます);
- Mac に USB で接続 (`28de:1302`): 固有の ID と USB バスでパススルーされ、Bluetooth と同じく
  Input Monitoring が必要です。1 つの USB コントローラーを GameController のスタンドインに曖昧さなく
  対応付けられるときは、HID が余分な Xbox 360 パッドなしでそのプレイヤーのスロットを保持します。BLE
  パススルーは他の GameController パッドを抑制しません。パススルー中で VM が動作している間、ランチャーは
  排他的に開きます (`SeizeDevice`): GameController との共有オープンによりフィーチャーレポート 1 (Steam の
  コマンドチャネル) が STALL し、Steam の再試行で 1–2 秒ごとに入力が切れたためです。保持中はコントローラーの
  マウスとキーボード (リザードモード) および GameController 入力は Mac で利用できず、他のアプリは
  排他アクセスエラーを受け取ります。VM が一時停止/停止中、コントローラーがパススルーされていない場合、
  または macOS が拒否した場合 (ログに記録) は共有のままです。VM の一時停止中は HID 入力が破棄されますが、
  一時停止が排他オープンを解放するため、ボタン押下は GameController スタンドインを通じてスリープ中の
  ゲストを起こします (ゲストに Xbox パッドは作成されません);
- Puck 経由 (`28de:1304`): Puck のインターフェース 2–5 がコントローラースロットで、コントローラー自身の
  レポートディスクリプターを持ちます。SDL と Steam は Puck のコントローラーを USB インターフェース番号
  だけで識別しますが、uhid デバイスにはその番号がないため、コントローラー状態を持つスロットは有線の
  Steam Controller (`28de:1302`、USB バス) としてゲストへ渡されます。2 秒間コントローラー状態のない
  スロットは再び削除され (コントローラーがオフ、別スロットや Bluetooth へ移動)、Puck の GameController
  パッドがあれば通常のパッドに戻ります。ワイヤレスの状態でタイムアウトは延長されず、Disconnect 状態で
  即座にスロットが削除されます。有効な各スロットは Bluetooth コントローラーと同様にプレイヤーを予約
  できます。余分な Xbox 360 パッドを避けるため、ランチャーはスロットと GameController の公開を接続順に
  対応付け (GameController は対応するスロットを公開しません)、その HID スロットがプレイヤーを獲得した
  場合のみ公開を抑制します。パススルーされたスロットは USB コントローラーと同様に排他的に開かれ、VM の
  一時停止中は再び共有されます。macOS が Puck コントローラーを GameController として公開すれば、ボタン
  押下でスリープ中のゲストを起こせます。ウェイクハンドラーはゲストに Xbox パッドを作成しません。

ランチャーはゲストがシャットダウンまたは再起動を告知したときに排他オープンを解放します。ゲストのパッド
サービスのみが予期せず停止した場合、macOS はゲスト側のポートクローズを認識できないため、サービスが再び
`hello` と言うか、VM が一時停止または停止するまでデバイスが排他的なまま残ることがあります。

このレポートディスクリプターにはキーボードとマウスのコレクション (コントローラーのデスクトップモード) が
あるため、macOS は System Settings → Privacy & Security → **Input Monitoring** がある場合にのみ開きます:
ランチャーはそれを要求し、許可されるとすぐにデバイスを開きます
(`hid passthrough: Input Monitoring granted, reopening the HID manager`)。Settings → Controls → Controller
には、コントローラーがこの権限を必要とするときに警告が表示され、アクセスを要求して該当する System Settings
ペインを開く **Mac Input Monitoring Settings…** ボタンがあります。警告は Steam Controller または汎用 HID
マッチングが有効な間だけ表示されます。アクセスが既に有効なのにコントローラーが使えない場合は、ランチャーを
再起動してください。macOS は Bluetooth LE Steam Controller の 64 バイトのフィーチャーレポート 1 (Steam の
コマンドチャネル) を 65 バイトとして返すため、そのコントローラーの Bluetooth GET_REPORT バッファーだけが
ディスクリプターのサイズを超える余裕を持ちます。USB DualSense はディスクリプターどおりのサイズを取得します
(そのファームウェアのレポート 32 は 1.9.9 で余裕を持たせるとタイムアウトしました、STEAMAC-84)。切断された
コントローラーはランチャーが保持するデバイス参照によって削除されるため、USB または Bluetooth で再接続
すると新しいデバイスがパススルーされます。デバイスの解放は入力および削除コールバックの登録解除も行います:
IOHIDDevice はクローズ後もコールバックを保持し、GameController に渡して戻された汎用コントローラーは同じ
参照を通じて再度開かれます (STEAMAC-CV: 解放されたラッパーのコールバックが VM をクラッシュさせました)。
パススルーされた Steam Controller のファームウェアをゲストの Steam から更新しても完了しません (Puck 経由
でも USB 経由でも確認)。VM が動作していないときに Mac の Steam で更新してください。

**複数のコントローラー。** Settings → Controls → Controller → **Virtual controller** で 0 (Off)〜4 個の
仮想ゲームパッド (次回起動時に作成する `fx.pad` ポート数、既定 1) を選べます。ポートごとにゲストの
パッドサービスが 1 本起動するため、ポートを減らすとゲストのプロセスも減ります。2〜4 にすると追加の
コントローラーがプレイヤー 2–4 になり、それぞれゲスト内に独自のゲームパッドを持ち、ローカル協力プレイが
できます。各プレイヤーは virtio-console ポートを持ちます: プレイヤー 1 は上記の
`fx.pad`、プレイヤー 2–4 は `fx.pad2` … `fx.pad4` で、それぞれポート名にちなんだ `fx-pad@.service` の
インスタンス (同じ `fx-progress-agent pad` を `FX_PAD_PORT` 付きで実行し、udev が起動) が処理します。
したがってポート上のプロトコルはどのプレイヤーでも同じで、パッドのランブルはそれを操作している
コントローラーで再生されます。プレイヤーには、そのポートのゲストサービスが `hello` と言ってから
コントローラーが割り当てられます: `fx-pad@.service` のないゲストレイヤーでは 1 つのパッドのままです。
Settings で選んだコントローラーは、Bluetooth LE Steam Controller がすでにそのプレイヤーを占有している
場合を除き、プレイヤー 1 になります。プレイヤーは切断されるまでコントローラーを保持し (他のプレイヤーは
繰り上がりません)、再接続されたコントローラーは最初の空きプレイヤーを取ります。Bluetooth LE Steam
Controller もプレイヤーを保持します: 下位プレイヤーの切断で繰り上がらず、新たに接続された GameController
コントローラーが追い出すこともできません。BLE コントローラーの切断はプレイヤーを解放し、再接続すると
最小の空き使用可能プレイヤーを取ります。**Appears in SteamOS as** は既定を設定します。各プレイヤー
カードではボタン、スティック、トリガーをテストし、そのコントローラーが切断されるまで別のゲストパッド
種類を選べます。**Default** で共有設定に戻ります。`--pad` はセッション中の種類を固定します。A/B 入れ替えと
デッドゾーンは共有のままです。パススルーのチェックボックスは物理 DualSense にのみ表示されます。
パススルーされるのはプレイヤー 1 の DualSense のみで、他のプレイヤーのコントローラーも DualSense の間は
行われません (GameController はどの HID デバイスが誰のものかを示しません): その場合は両方とも uinput
パッドになります。Steam Controller は任意の空き使用可能プレイヤーでパススルーされます (上記参照)。
**Virtual controller** が 1 の場合: プレイヤー 1 のみ使用します。BLE Steam Controller は既存の GameController コントローラーを
追い出さず、新しい GameController コントローラーは BLE がすでにそのプレイヤーを所有している場合は
待機します。

`--control-fifo` のテストコマンド: `pad on` (コントローラーなしのパッド、`--input-selftest` が使うもの)、
`pad off`、`pad test` (A + 左スティック) — いずれもプレイヤー番号を取ります (`pad on 2`、省略時は 1) —
および `pad state` (ゲストのパッド、最後のランブルレベル、ゲストが HID デバイスを受け入れるか、接続された
DualSense と Steam Controller、パススルーされた入力レポート)。
