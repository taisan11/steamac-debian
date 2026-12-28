# Updates and privacy

← [Manual](README.md)

## What is sent

- **Nothing is uploaded automatically.** Crash reporting and game statistics are removed from this fork.
- **Update check**: when enabled, the app asks GitHub (`api.github.com`) for the newest release at most
  every 6 hours; only the app version is sent. In-app updates use Sparkle.
- **Report a Problem** saves the report folder locally (see [Report a Problem](report-a-problem.md)).
  You decide whether to attach it to a GitHub issue.
- The guest's Steam client and games talk to Valve's services as they do on any Steam installation.

## Update check

Settings → General → **Check for updates at startup** (on by default; never in the development
launcher). **Check for Updates…** in the app menu checks at any time.
