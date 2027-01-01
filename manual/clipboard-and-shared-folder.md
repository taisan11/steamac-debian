# Clipboard and shared folder

**English** · [日本語](ja/clipboard-and-shared-folder.md)

← [Manual](README.md)

## Clipboard

Settings → General → **Share clipboard with SteamOS** (on by default, applies now): text (UTF-8)
and PNG images copied on the Mac can be pasted in the Debian guest (Ctrl+V in Steam text fields
and games) and the other way round; limits are 1 MiB of text and 16 MiB per image (larger items
are skipped with a log line). Items that password managers mark as concealed or transient
(`org.nspasteboard.ConcealedType` / `TransientType`) stay on the Mac unless **Include concealed
(password manager) items** is on. The launcher checks the pasteboard's `changeCount` on a 0.5 s
timer only while the app is active and the VM runs, and once on every activation — never in the
background, while suspended or asleep. The clipboard content already present when the launcher
starts, when the guest agent connects, or when sharing is switched on is not pushed by itself:
only items copied after that are sent. Images from the guest land on the Mac as PNG + TIFF.

Transport: the virtio-console port `fx.clipboard`, framed binary messages (`HELLO` / `STATE` /
`SET` with sequence numbers / `ACK`; `host/launcher/Sources/steamac-vm/Clipboard.swift`,
`guest/progress-agent/src/clipboard.rs`). In the guest the user service
`fx-clipboard-agent.service` (`fx-progress-agent clipboard`, started by `steamac-session`) owns and
watches `CLIPBOARD` on the guest gamescope Xwayland displays (`:0` Steam / `:1` games; XFixes;
TARGETS, UTF8_STRING,
text/plain;charset=utf-8, TEXT, STRING, image/png, INCR above 256 KiB). Echo suppression is by
content, so one copy is one transfer. The selection present when a display appears is not sent to
the Mac; the shared content is offered there instead. `--control-fifo` has `chord KEYCODE ctrl`
(e.g. `chord 9 ctrl` = Ctrl+V in the guest) and `set shareClipboard on|off`.

## Shared folder

**Settings → Advanced → Shared folder** (next start) exposes one Mac folder to the Debian guest as
a virtio-fs device tagged `macshare`, mounted at **Mount point in SteamOS** (default
`/home/steam/MacShare`) on every boot. Files are read and written in place, nothing is copied:
games stored on the Mac load at the Mac disk's speed, and what the guest writes there is on the
Mac at once. Off by default (no folder chosen). Command line: `--share DIR`,
`--share-mount PATH`, `--no-share` for one launch.

**Use as a Steam library** is on by default when a folder is shared (next start). The guest
creates **`<mount>/SteamLibrary/steamapps`** and registers `<mount>/SteamLibrary` before Steam
starts; no “Add Drive” dialog is needed. In Steam's Storage settings and install-location picker
it is a second library named **Mac Share**. `--share-library` / `--no-share-library` overrides
this for one launch; turning it off does not delete files or remove an already registered library.

Registration is **once per guest library path**. Removing it later in Steam is respected, even
after selecting another share and switching back. The marker is
`~/.local/share/Steam/config/steamac-share-library.json` (next to `config.vdf`); to register a
removed path automatically again, remove that path from the marker with Steam stopped. Changing
only the Mac folder while keeping the same guest mount path does not register it again.

**Filesystem: APFS recommended.** Proton stores Windows prefixes in each library's
`steamapps/compatdata`; these need symbolic links, not just writable game files. The hook probes
creating and following a symlink on the mounted share as `steam`, and skips registration if that
fails (including exFAT, which has no symlinks). A normal case-insensitive APFS share remains
case-insensitive in Linux: games that require distinct case-only filenames still need a
case-sensitive volume or the VM's internal library. This does not convert a Mac/Windows Steam
library into a Linux one; use a separate folder for the guest.

Implementation: `steamac-share.service` runs `/usr/local/bin/steamac-mount-share` (reads
`steamac.share=PATH`, validates it is under `/home/steam/`, refuses symlinks, mounts
`virtiofs macshare`). Before Steam starts, `steam-share-library` checks the exact mount point with
`findmnt -t virtiofs` before touching any files; it atomically edits `steamapps/libraryfolders.vdf`
and `config/libraryfolders.vdf`, preserving existing entries; Steam assigns IDs and sizes itself.
With a previously registered share absent, Steam keeps the entry but logs “Install folder … not
mounted”; the share is not usable until it returns. The hook leaves both the list and marker alone
in that case. Keep an external volume connected before starting the VM; reconnect and restart if
missing.

The launcher adds the device with `krun_fs_device_new` and passes `steamac.share=PATH` on the
kernel command line; a missing folder at start is logged and skipped (only an explicit `--share`
refuses to start). The Settings row shows it in red as not found.

**Security.** Per libkrun's security model, virtio-fs does not confine the guest to the shared
directory: on macOS the lookup does not filter `..`, and the launcher is not sandboxed. With a
share set, root in the guest can potentially read anything your Mac user can read, and write
where that user can write. Share only with a guest you trust, and keep the share off when you do
not need it.
