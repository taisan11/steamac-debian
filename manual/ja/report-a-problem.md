# 問題の報告

[English](../report-a-problem.md) · [Русский](../ru/report-a-problem.md) · [简体中文](../zh/report-a-problem.md) · **日本語**

← [マニュアル](README.md)

うまく動かない場合は、ランチャーからレポートを保存してください: **Help → Report a Problem…**、
Settings → General の **Report a Problem…** ボタン、ストールカードの **Report…** リンク、または予期しない
VM 終了後の「stopped unexpectedly」ウィンドウにある **Report…** ボタンです。

レポートは**この Mac に保存**されます。アプリは何もアップロードしません。開発者に調べてほしい場合は、
フォーク (`taisan11/steamac-debian`) の GitHub Issue にレポートフォルダーを添付してください。

ダイアログには説明欄 (何をしたか、何を期待したか、何が起きたか) とチェックボックスがあります:

- **Include launcher logs** (有効) — このセッションのランチャー、libkrun、virglrenderer、KosmicKrisp の
  メッセージ (直近約 2 MB) と `perf:`/`stall:` 行。`/Users/<name>` → `~`、ユーザー名とコンピューター名、
  メールアドレス、IP アドレスは伏せられます。
- **Include guest logs** (有効) — ゲストコンソールと、ゲストエージェントが収集した `guest-logs.tar.gz`
  アーカイブ (journal、dmesg、Steam/Proton ログなど。Steam ID、アカウント名、メールアドレスは判別できる
  範囲で除去されます)。
- **Include a screenshot of the VM window** (既定オフ。Steam のアカウント名が写る場合があります)。

常に含まれるもの: アプリ、macOS、ライブラリのバージョン、Mac のモデル、GPU、ディスク容量、ランチャー設定
(パスワードや Keychain の項目は含まれません)。

レポートフォルダーは `~/Library/Logs/es.fxgam.steamac/reports/<date>-<id>/` に書き込まれます。
