# dyson-homebridge

Put a Dyson Spot+Scrub Ai robot vacuum (or a 360 Vis Nav), and any Dyson air purifier on the same MyDyson account, in the Apple Home app, using [Matterbridge](https://matterbridge.io) on a Mac and the [matterbridge-dyson-robot](https://github.com/thoukydides/matterbridge-dyson-robot) plugin over Matter.

The robot appears in Home as a real robot vacuum. You can start, pause, and dock it; clean single rooms; choose Vacuum, Mop, or Vacuum and Mop; pick Auto, Quick, Quiet, or Max; see battery, dock activity, and faults; and control it with Siri.

> **Spot+Scrub Ai support in the plugin is experimental.** It was built from another owner's logs and hasn't been tested on the robot by its author. See [the guide](docs/setup-guide.md) for what to expect and how to report problems.

## Quick start

You need a Mac that stays on at home, [nvm](https://github.com/nvm-sh/nvm#installing-and-updating), an admin password, the robot in your MyDyson account, and iOS, iPadOS, or tvOS 18.4 or later on every device that controls it.

1. Install Node.js 24, Matterbridge as a service, and the plugin:

   ```bash
   scripts/setup.sh
   ```

2. In the Matterbridge UI (`scripts/mb.sh ui`), open the plugin config, sign in to MyDyson with START AUTH and the emailed code, then CONFIRM and restart.
3. Protect your MyDyson password, which is now saved in Matterbridge's data:

   ```bash
   scripts/mb.sh protect
   ```

4. Get the robot's own pairing code, then add it in Home with Add (+), Add Accessory, More options:

   ```bash
   scripts/mb.sh codes
   ```

5. Match room names between MyDyson and Home.

The full walkthrough, with what each step does and why, is in [docs/setup-guide.md](docs/setup-guide.md).

## Scripts

| Script | What it does |
|---|---|
| `scripts/setup.sh` | Installs Node.js with nvm, Matterbridge and the plugin, and a launchd service that starts at boot and runs as you. Keeps the Mac awake on power and protects Matterbridge's data. Safe to run again. Add `--dry-run` to preview. |
| `scripts/mb.sh` | Everyday commands: `restart`, `start`, `stop`, `status`, `logs`, `reinstall`, `codes` (the robot's pairing code; `--bridge` for air purifiers), `protect`, and `ui`. |
| `scripts/doctor.sh` | Checks the whole install and explains anything off. Read-only. |
| `scripts/check-log.sh` | Reads the Matterbridge log and explains the messages that matter for the robot. |
| `scripts/allow-capability.sh` | Lets the plugin accept capability names that newer Dyson firmware reports, when the plugin rejects your device list over them. Backs up what it changes; `--revert` undoes it. |
| `scripts/redact-log.sh` | Removes your MyDyson token, pairing codes, serial numbers, and email addresses from a log before you share it. |

All scripts run on the bash 3.2 that ships with macOS. Each one takes `--help`.

## Privacy

Never commit, sync, or upload `~/.matterbridge` or `~/.mattercert`. They hold your MyDyson password in plain text, a Dyson session token, and the keys of your Matter pairings. This repository's `.gitignore` blocks those files in case you copy any in. The log includes your token and pairing codes, so run it through `scripts/redact-log.sh` before you share it.

## Development

```bash
tests/run.sh
```

```bash
shellcheck -x scripts/*.sh scripts/lib/common.sh tests/run.sh
```

The log fixtures follow the message formats in the Matterbridge and plugin source. The setup dry-run tests use a fake nvm and skip when run as root. CI runs both on macOS (with `/bin/bash` 3.2) and Ubuntu.

## Credits

The plugin, matterbridge-dyson-robot, is by Alexander Thoukydides (ISC license), and Matterbridge is by Luligu (Apache 2.0 license). See [docs/setup-guide.md](docs/setup-guide.md#credits-and-links).
