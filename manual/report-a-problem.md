# Report a Problem

**English** · [Русский](ru/report-a-problem.md) · [简体中文](zh/report-a-problem.md) · [日本語](ja/report-a-problem.md)

← [Manual](README.md)

If something does not work, save a report from the launcher: **Help → Report a Problem…**, the
**Report a Problem…** button in Settings → General, the **Report…** link on the stall card, or the
**Report…** button in the “stopped unexpectedly” window after an unexpected VM exit.

The report is **saved on this Mac**; the app uploads nothing. Attach the report folder to a GitHub
issue on the fork (`taisan11/steamac-debian`) if you want the developers to look into the problem.

The dialog has a description (what you did, what you expected, what happened) and checkboxes:

- **Include launcher logs** (enabled) — messages from the launcher, libkrun, virglrenderer and
  KosmicKrisp for this session (last ~2 MB) and `perf:`/`stall:` lines; `/Users/<name>` → `~`, user
  and computer names, email addresses and IP addresses are redacted.
- **Include guest logs** (enabled) — the guest console and a `guest-logs.tar.gz` archive collected
  by the guest agent (journal, dmesg, Steam/Proton logs, and so on; Steam IDs, account names and
  email addresses are removed where recognisable).
- **Include a screenshot of the VM window** (off by default; may show your Steam account name).

Always included: app, macOS and library versions, Mac model, GPU, disk sizes and launcher settings
(never passwords or Keychain items).

The report folder is written under `~/Library/Logs/es.fxgam.steamac/reports/<date>-<id>/`.
