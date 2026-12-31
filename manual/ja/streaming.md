# ネットワークとリモートプレイ

[English](../streaming.md) · [Русский](../ru/streaming.md) · [简体中文](../zh/streaming.md) · **日本語**

← [マニュアル](README.md)

## LAN ネットワークと Steam Remote Play

通常のネットワークは gvproxy のユーザーモード NAT を使います (ゲスト内は `192.168.127.2`)。LAN ブロードキャストは
この NAT を越えません。**Settings → Advanced → LAN Remote Play** (次回起動)、または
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
