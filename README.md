# dyson-homebridge

Put a Dyson 360 Vis Nav robot vacuum in the Apple Home app, using Homebridge on a Mac and the [homebridge-dyson-vis-nav](https://www.npmjs.com/package/homebridge-dyson-vis-nav) plugin over Matter.

The vacuum appears in Home as a real robot vacuum: start, pause, and dock it; clean single rooms; pick Auto, Quick, Quiet, or Max; see battery and errors; and control it with Siri.

## Quick start

You need a Mac that stays on at home, [nvm](https://github.com/nvm-sh/nvm#installing-and-updating), an admin password, the vacuum in your MyDyson account, and iOS, iPadOS, or tvOS 18.4 or later on every device that controls it.

1. Install Node.js 24, Homebridge as a service, and the plugin:

   ```bash
   scripts/setup.sh
   ```

2. In the Homebridge UI (`scripts/hb.sh ui`), sign in to MyDyson in the plugin's settings, then turn on the plugin's child bridge with Matter enabled. Restart Homebridge.
3. Protect your MyDyson password, which is now in `config.json`:

   ```bash
   scripts/hb.sh protect
   ```

4. Get the vacuum's own pairing code, then add it in Home with Add (+), Add Accessory, More options:

   ```bash
   scripts/hb.sh codes
   ```

5. Match room names between MyDyson and Home.

The full walkthrough, with what each step does and why, is in [docs/setup-guide.md](docs/setup-guide.md).

## Scripts

| Script | What it does |
|---|---|
| `scripts/setup.sh` | Installs Node.js with nvm, Homebridge and its UI as a service, and the plugin. Keeps the Mac awake on power and protects `config.json`. Safe to run again. Add `--dry-run` to preview. |
| `scripts/hb.sh` | Everyday commands: `restart`, `start`, `stop`, `status`, `logs`, `reinstall`, `codes`, `protect`, and `ui`. Names nvm's Node explicitly, so `sudo` can't pick up Homebrew's. |
| `scripts/doctor.sh` | Checks the whole install and explains anything off. Read-only. |
| `scripts/check-log.sh` | Reads the Homebridge log and explains known messages, most of which are normal. |
| `scripts/redact-log.sh` | Removes pairing codes, serial numbers, and email addresses from a log before you share it. |

All scripts run on the bash 3.2 that ships with macOS. Each one takes `--help`.

## Privacy

Never commit, sync, or upload `~/.homebridge`. It holds your MyDyson password in plain text, a Dyson session token, pairing codes, your vacuum's serial number, and maps of your home. This repository's `.gitignore` blocks those files in case you copy any in. Run logs through `scripts/redact-log.sh` before you share them.

## Development

```bash
tests/run.sh
```

```bash
shellcheck -x scripts/*.sh scripts/lib/common.sh tests/run.sh
```

The setup dry-run tests use a fake nvm and skip when run as root. CI runs both on macOS (with `/bin/bash` 3.2) and Ubuntu.

## Credits

The plugin, homebridge-dyson-vis-nav, is by Oliver Rummeyer (ISC license). The setup guide is adapted from one by @Pong. See [docs/setup-guide.md](docs/setup-guide.md#credits-and-links).
