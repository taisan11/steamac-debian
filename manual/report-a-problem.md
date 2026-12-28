# Report a Problem

← [Manual](README.md)

If something does not work, save a report from the launcher: **Help → Report a Problem…** (or from
the app menu), the **Report a Problem…** button in Settings → General, the **Report…** link on the
stall card, and the **Report…** button in the “stopped unexpectedly” window after an unexpected VM exit.

The report is **saved on this Mac**; the app uploads nothing. Attach the report folder to a GitHub
issue if you want the developers to look into the problem.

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

The report folder is written under `~/Library/Logs/<app domain>/reports/<date>-<id>/`.
