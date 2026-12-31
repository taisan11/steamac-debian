# Updates and privacy

**English** · [Русский](ru/privacy-and-updates.md) · [简体中文](zh/privacy-and-updates.md) · [日本語](ja/privacy-and-updates.md)

← [Manual](README.md)

## What is sent

- **Nothing is uploaded automatically by the launcher.** Crash reporting (Sentry), game statistics
  and the Sparkle automatic updater are removed from this fork.
- **Guest components** (`Image`, `debian-rootfs.img`, `gvproxy`) are downloaded from GitHub on
  demand: `Image.gz` and `debian-rootfs.img.gz` come from the newest published release of
  `taisan11/steamac-debian` and are verified against that release's `SHA256SUMS`; `gvproxy` is
  fetched from its pinned upstream GitHub release and verified against a built-in SHA-256.
  Files are cached in `~/Library/Application Support/es.fxgam.steamac/guest-assets`.
- **Root filesystem updates are manual**: Settings → Advanced → Disk image → **Update rootfs…**
  downloads the release's `debian-rootfs.img.gz`, verifies it, and re-images only partition 1
  (`rootfs`) while keeping `home`. The cached rootfs image is discarded after a disk is created or
  re-imaged.
- **Report a Problem** saves the report folder **locally** on this Mac; nothing is uploaded. Attach
  it to a GitHub issue yourself if you want to share it (see [Report a Problem](report-a-problem.md)).
- The guest's Steam client and games talk to Valve's services and game publishers as they do on
  any Steam installation. Inside the guest, `steamac-ge-proton` contacts GitHub when you run it.

## Updates

- The launcher itself has no automatic update check or appcast in this fork. Download a newer DMG
  from the fork's GitHub Releases manually.
- Guest kernel/rootfs updates are delivered through GitHub Releases and applied with **Update
  rootfs…** (or by creating a new disk). The Debian guest is single-slot; there is no A/B OTA
  rollback, but keeping the previous rootfs image allows a manual rollback.
- Steam client updates, Proton downloads and game updates happen inside Steam as usual.
