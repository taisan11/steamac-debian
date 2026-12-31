# ストリーミングとリモートプレイ

[English](../streaming.md) · [Русский](../ru/streaming.md) · [简体中文](../zh/streaming.md) · **日本語**

← [マニュアル](README.md)

## LAN ネットワーキングと Steam Remote Play

通常のネットワークは gvproxy のユーザーモード NAT を使います (ゲスト内は `192.168.127.2`)。LAN ブロードキャストは
この NAT を越えません。**Settings → Network and Streaming → LAN Remote Play** (次回起動)、または
`--lan-remote-play` が、ランチャー側のディスカバリーリレーと同一ポート転送を有効にします: UDP
**27031–27036**、TCP **27036–27037** を Mac からゲストへ転送します。**既定はオフ**です: 有効にすると
Steam の Remote Play サービスが他のマシンに公開され、SSH とは独立しています。
`--no-lan-remote-play` で 1 回の起動のみ無効化でき、ネットワークをオフにしても無効になります。

macOS の **Local Network** 権限と、Mac/ゲストのファイアウォールでの受信トラフィックを許可してください。
Steam Link と Mac は**同じ IPv4 サブネット**上にある必要があります (Wi-Fi クライアント分離、ゲスト
ネットワーク、VLAN、ルーテッドディスカバリー、IPv6 のみの LAN は未対応)。ゲストの Steam で Remote Play を
有効にし、手動ペアリングには `192.168.127.2` ではなく Mac の LAN アドレスを使ってください。Steam Link は
サスペンド中の VM を起こせません: 再接続の前に Mac のウィンドウ、Dock アイコン、またはコントローラーから
起こしてください。ランチャーログにはリレーの状態とカウンター、gvproxy のライブ転送とログ、ゲストの
アドレス、ルート、リッスン中のソケットが含まれます。

Mac 側の Steam クライアントがこれらのポートを所有している場合は終了してください。ランチャーは UDP 27036 を
共有も奪取もせず、競合を `remote-play: disabled for this boot` とログに記録し、転送をロールバックします。
Mac の Steam クライアント自身の UDP 27036 ブロードキャストはゲストへは中継されません。

リレーは Steam クライアントの identity と未知の protobuf フィールドを保持し、ステータスのアドレス
ヒントを Mac の LAN IPv4 アドレスに置き換え、転送が同じポート番号を使うためポートを維持します。
ゲストのステータス告知は実際のディスカバリークエリによって 5 秒ごとに更新されます (gvproxy は未要求の
ゲストサブネットブロードキャストをエクスポートしません)。Steam が応答しない場合はステータスを
捏造しません。Steam はサインアウト中のホストを告知しない場合があります。
`--selftest-remote-play` は VM を起動せずにパケット解析とアドレス書き換えを検証します。
実際の LAN プローブ (Mac 上または 2 台目のマシン) には次を実行します:
`python3 scripts/test/remote-play-discovery.py --bind <LAN-IP> --broadcast <subnet-broadcast> --expect-host <Mac-LAN-IP>`。
これは一時ポートを使い、実際の Steam 応答と書き換え後のアドレスを表示し、ホストが応答しない場合は
失敗します。ペアリングやストリーミングの成功を主張するものではありません。
プロトコル参考: [Valve の Remote Play ネットワーク設定](https://help.steampowered.com/en/faqs/view/3E3D-BE6B-787D-A5D2)、
[Steam remote-client protobufs](https://github.com/SteamDatabase/Protobufs/blob/master/steam/steammessages_remoteclient_discovery.proto)、
[discovery envelope framing](https://github.com/OpenSourceLAN/steam-discover/blob/master/listener.js)。

## Moonlight でのストリーミング

**Settings → Network and Streaming → Enable Moonlight streaming** を有効にすると、組み込みの GameStream
ホストが即時にオンになります。**既定はオフ**で、ウィンドウ表示の VM プロセスでのみ利用できます。
信頼できるローカルネットワーク上の別の端末に [Moonlight](https://moonlight-stream.org/) をインストールし、
macOS の **Local Network** アクセスと受信接続を許可し、Moonlight でこの Mac を選択します (または Mac の
LAN アドレスを手動で追加)。Mac のペアリングウィンドウで、その端末に表示された 4 桁の PIN を入力してから、
Moonlight でゲストセッションを起動します。

**Moonlight** セクションにはホスト/セッションの状態と、ペアリング日付付きのペアリング済みデバイスが
表示されます。**Revoke** はデバイスのアクセスを削除して現在のストリームを終了し、再ペアリングが必要に
なります。**End stream** は現在のセッションを切断しますが取り消しはしません。ストリーミングを無効に
するとリスナーが閉じ、セッションが終了します。VM のサスペンドやゲストのスリープでもストリーミングは
停止してリスナーが閉じ、復帰後も設定が有効なら再開します。クライアントがストリーミング中は、ランチャーの
バックグラウンドゲーム一時停止設定はゲームを凍結しません。

Mac は有効時は TCP **47984, 47989** をリッスンし、セッション中は TCP **48010** / UDP **47998–48000** を
使います。Bonjour ディスカバリーは **_nvstream._tcp** を使います。これらのポートをインターネットに
公開しないでください。これは **Network and Streaming → LAN Remote Play** とは独立で、Steam Link、
ゲストの Steam Remote Play、仮想ディスプレイを必要としません。

ストリームには、表示中の DXMT ゲームレイヤーを含むゲストディスプレイとゲストの再生音声が含まれます —
Mac のデスクトップ、ランチャーのオーバーレイ、マイクは含まれません。H.264 / 対応ハードウェアの HEVC と
Opus が使われ、画面収録権限や音声ループバックドライバーは不要です。Moonlight が要求する解像度が一時的に
ゲストディスプレイを占有します (VM の最大値内の偶数サイズ)。ストリーム終了時はウィンドウのサイズが
復元され、「Guest display follows the window size」がオフなら以前のゲスト解像度が戻ります。同時に
ストリーミングできるクライアントは 1 つです。キーボード、マウス、タッチをマウスとして扱う入力、
コントローラーは同じ実行中のゲストを操作し、ローカル入力とリモート入力は共有されます。Moonlight の
コントローラーはセッション中、Mac のコントローラーより先に先頭のプレイヤースロットを使います。
**Additional controllers** がオフの場合、Mac のコントローラーはストリームが終わるまで待機します。
ストリーム終了後、Mac のコントローラーは通常のスロットに戻ります。

Moonlight は PS3、PS4、PS5 コントローラーを、信頼できるモデル識別子なしで同じ PlayStation タイプとして
報告します。ゲストではすべて DualSense として表示され、PS3 や PS4 のコントローラーでも PS5 のボタン
グリフになります。これは報告されるモデルが変わるだけで、対応する操作が変わるわけではありません。

HDR、ネイティブのペン/タッチ入力、映像暗号化は広告されません。信頼できる LAN で使用してください。
`--selftest-stream` は VM を起動せずにコンポーネントのプロトコル/メディアチェックを実行します。
