# Dyson Spot+Scrub Ai in Apple Home with Matterbridge: Mac setup guide

Your Dyson Spot+Scrub Ai shows up in the Apple Home app as a real robot vacuum, not a switch. Matterbridge runs on a Mac at home and passes it to Home over Matter, using the free [matterbridge-dyson-robot](https://github.com/thoukydides/matterbridge-dyson-robot) plugin. The same steps work for a Dyson 360 Vis Nav, and a Dyson air purifier on the same MyDyson account comes along too (see [Add a Dyson air purifier](#add-a-dyson-air-purifier)).

- Start a clean, pause it, and send the robot back to its dock from Home or Control Center.
- Clean single rooms, using the zones you set up in the MyDyson app.
- Choose what it does: Vacuum, Mop, or Vacuum and Mop.
- Choose the suction power: Auto, Quick, Quiet, or Max.
- See battery level, charging, docked, emptying the bin, cleaning the mop, filling the water tank, and faults.
- Use Siri: "Hey Siri, start the vacuum" or "Hey Siri, send the vacuum to its dock."

> **Spot+Scrub Ai support is experimental.** The plugin's author added it from MQTT logs another owner shared, without testing it on the robot. The plugin warns at every start that some warnings, errors, or missing features are likely. Vacuum and wash repetitions and hydration level aren't available in Home; set those in the MyDyson app. If something doesn't work, see [Report a problem](#report-a-problem).

Steps 1 to 3 are automated by `scripts/setup.sh`. Steps 4 to 6 happen in the Matterbridge web UI and the Home app.

## Before you start

| You need | Why |
|---|---|
| A Mac that stays on at home | Matterbridge has to be running for Home to reach the robot. |
| [nvm](https://github.com/nvm-sh/nvm#installing-and-updating) | Installs Node.js. `setup.sh` uses it. |
| Node.js 24.21.0 or later (or 22.23.2 or 26.10.0 or later) | The versions the plugin accepts. `setup.sh` installs Node 24 for you. |
| iOS, iPadOS, or tvOS 18.4 or later | On every device that should control the robot, including your home hub. |
| The robot added to your MyDyson account | The plugin signs in to the same account. |
| An admin password for the Mac | A few steps use `sudo`. |

## Steps 1 to 3: Run the setup script

From this repository's folder:

```bash
scripts/setup.sh
```

It's safe to run again: it skips anything already done. It asks for your password when it needs `sudo` and prints each command before it runs it. To see the commands without running them, add `--dry-run`.

| Option | What it does |
|---|---|
| `--node 22` or `--node 26` | Uses another supported Node.js version instead of 24. |
| `--upgrade` | Reinstalls Matterbridge and the plugin at their latest versions. |
| `--fix-nvm-dir` | Repairs a stale `NVM_DIR` line in `~/.zshrc`, keeping a backup. |
| `--skip-sleep` | Leaves the Mac's sleep setting alone. |
| `--skip-permissions` | Leaves Matterbridge's data readable by other accounts on the Mac. |

The rest of this section explains what the script does, so you can follow along or fix things by hand.

### Step 1: Node.js

The script installs Node 24 with nvm if you don't have Node 24.21.0 or later, and makes it nvm's default. If nvm fails with "Permission denied" on a folder that doesn't exist, your `~/.zshrc` points nvm at the wrong place, often left over from an old Mac. `setup.sh` warns about it, and `setup.sh --fix-nvm-dir` sets it back to `export NVM_DIR="$HOME/.nvm"`.

If you also have Node from Homebrew, that's fine. Every command in this kit, and the service itself, names nvm's Node by its full path, so `sudo` can't pick up a different one.

### Step 2: Matterbridge and the plugin

The script installs both with npm, into nvm's Node 24:

```bash
npm install -g --omit=dev matterbridge@latest matterbridge-dyson-robot@latest
```

Then it registers the plugin with Matterbridge (`matterbridge --add matterbridge-dyson-robot`).

### Step 3: Matterbridge as a service

The script writes a launchd job at `/Library/LaunchDaemons/matterbridge.plist`. It:

- Starts Matterbridge when the Mac starts, without anyone logging in
- Runs it as your user, not root, so its data stays in your home folder and the web UI can install plugin updates without `sudo`
- Names nvm's Node directly
- Restarts Matterbridge if it stops
- Writes the log to `~/Library/Logs/Matterbridge/matterbridge.log` and `.err`

It also sets the Mac not to sleep while it's plugged in (`sudo pmset -c sleep 0`). Otherwise the robot drops out of Home.

The job's label is `matterbridge`, the same as in Matterbridge's own macOS docs. If you set Matterbridge up from those docs before, `setup.sh` replaces that root-run job with one that runs as you. The old settings stay in `/usr/local/etc/matterbridge` and aren't moved.

After you upgrade Node.js, run `scripts/mb.sh reinstall` so the service uses the new version. `setup.sh` does this for you when it installs the upgrade.

## Step 4: Sign in to MyDyson

1. Open the Matterbridge UI at <http://localhost:8283>, or run `scripts/mb.sh ui`.
2. Open the **matterbridge-dyson-robot** plugin config.
3. Check that **provisioningMethod** is set to "Connect via AWS IoT gateway / Configure using MyDyson account." The Spot+Scrub only works this way.
4. Under **MyDyson Account Configuration**, enter the email and password you use in the MyDyson app. If your account is registered in China, choose the `china` option.
5. Click **START AUTH**. Dyson emails you a code (check your spam folder).
6. Enter the code, then click **SUBMIT CODE**.
7. When the messages say the account is authorized, click **CONFIRM** to save.
8. Restart Matterbridge from the UI, or run `scripts/mb.sh restart`.
9. Run `scripts/mb.sh protect`. Your MyDyson password is now saved in plain text in `~/.matterbridge/matterbridge-dyson-robot.config.json`, and this makes Matterbridge's data readable by your account only.

Leave **enableServerRvc** on (the default). It publishes the robot as its own Matter device, which is the only way Apple Home accepts a robot vacuum.

The log then lists the devices in your account, with "Supported" next to the robot. Run `scripts/check-log.sh` to confirm each step.

## Step 5: Add the robot to the Home app

Add the robot itself, using its own pairing code. Apple doesn't accept robot vacuums through a bridge, so Matterbridge publishes the robot as a separate Matter device, with its own code.

To print the robot's code, run:

```bash
scripts/mb.sh codes
```

It shows the robot's 11-digit manual code and a link that displays its QR code. It skips the code for the main **Matterbridge** bridge, which appears first in the log. If you have more than one robot, it shows a code for each one that isn't paired yet: add each robot separately.

In Home, tap Add (+), then Add Accessory, then More options. Choose the robot (named after the robot in MyDyson), or tap "My Accessory Isn't Shown Here" and enter the manual code. Choose a room and a name, and the robot appears as a robot vacuum tile.

Add the **Matterbridge** bridge only if you have a Dyson air purifier or other non-robot devices (see [Add a Dyson air purifier](#add-a-dyson-air-purifier)). With only the robot, the bridge is empty. If you added it by mistake, remove it in Home Settings, then Hubs & Bridges.

## Add a Dyson air purifier

The plugin also supports Dyson air purifiers and fans. If the purifier is in the same MyDyson account as the robot, there's nothing extra to install or sign in to: it appears automatically.

Supported families include Pure Cool and Purifier Cool, Pure Hot+Cool and Purifier Hot+Cool, Pure Humidify+Cool and Purifier Humidify+Cool, Pure Cool Link and Hot+Cool Link, and Purifier Big+Quiet. The plugin's README lists [every model it has been tested with](https://github.com/thoukydides/matterbridge-dyson-robot#compatibility).

1. Make sure the purifier is in your MyDyson account, then restart Matterbridge.
2. Run `scripts/check-log.sh`. Under Progress, it lists each device in your account by model, and says whether the plugin supports it.
3. Purifiers come through the main **Matterbridge** bridge, not as standalone devices like the robot. Pair the bridge once, using its code:

   ```bash
   scripts/mb.sh codes --bridge
   ```

4. In Home, tap Add (+), then Add Accessory, then More options, and choose **Matterbridge** or enter its manual code.

Each purifier then appears as:

| Tile | What it does |
|---|---|
| Air Purifier | On and off, fan speed or Auto, night mode, oscillation, and filter life |
| Air Quality Sensor | Air quality readings |
| Thermostat (Hot+Cool models only) | Heating |

Apple Home handles grouped Matter devices poorly, so the plugin shows these as separate tiles and leaves out separate temperature and humidity sensors by default. The plugin README's "Apple Home Limitations" section explains the settings that change this.

If `check-log.sh` says your purifier isn't supported, update the plugin with `scripts/setup.sh --upgrade`. If it's still unsupported, report the model upstream (see [Report a problem](#report-a-problem)).

### Another plugin for purifiers

[matterbridge-dyson-care](https://www.npmjs.com/package/matterbridge-dyson-care) is a purifier-only Matterbridge plugin. It offers more controls (oscillation angles, humidifying on Humidify+Cool models, child lock, UV light, and more), and it reaches the purifier on your home network first. It's newer, and its README says it hasn't been tested with every Matter app yet. It doesn't control robot vacuums, so matterbridge-dyson-robot stays for the robot.

If you use it, keep the purifier out of matterbridge-dyson-robot, or it appears in Home twice. In the matterbridge-dyson-robot config, add the purifier's serial number (from the MyDyson app) to **blackList**, then restart Matterbridge.

> If your device list was rejected (a "Dyson cloud reply" error), no device shows up, including the purifier. Fix that first: see [New firmware capabilities](#new-firmware-capabilities).

## Step 6: Match room names between MyDyson and Home

Give each room the same name in the MyDyson app and in Home. Home has no setting to link the robot's rooms to Home rooms. It lists them by the names the robot reports, so matching names keep the two lined up.

1. In Home, look at your room list. Note any room the robot cleans that isn't there, and any two rooms with the same name.
2. Rename rooms in MyDyson or in Home so each room the robot cleans has one exact match. Add a room in Home for any that's missing.
3. If Home still shows old names after you rename a zone in MyDyson, restart Matterbridge and reopen Home.

Room cleans use each zone's own settings from the MyDyson app, such as vacuum only or vacuum and mop. The mode you choose in Home applies to whole-home cleans.

Renaming a Home room also changes Siri commands for its devices ("turn off the bedroom lights").

## Troubleshooting

Run `scripts/doctor.sh` first. It checks the Mac, Node.js, Matterbridge, the service, and file permissions, then reads the log and explains the messages below. To check only the log, run `scripts/check-log.sh`.

| What you see in the log | What it means | What to do |
|---|---|---|
| dysonAccount is missing | The plugin has no MyDyson account yet. Expected right after setup. | Sign in (Step 4). |
| The plugin matterbridge-dyson-robot is in error state | A plugin failed to start, so Matterbridge holds back the whole bridge. | Fix the error logged just before it, then restart. |
| MyDyson account requires authorisation | The plugin hasn't signed in yet. | Sign in (Step 4). |
| Check your email … containing an OTP code | Dyson emailed you a code. | Enter it, click SUBMIT CODE, then CONFIRM. |
| MyDyson account access authorised; Restart Matterbridge | Sign-in worked. | Run `scripts/mb.sh restart`, then `scripts/mb.sh protect`. |
| MyDyson account token expired | The saved sign-in stopped working. | Sign in again (Step 4). |
| Too many requests | Dyson is limiting sign-in attempts. | Wait a few minutes. |
| Unexpected structure of Dyson cloud API response | Dyson's cloud sent a value the plugin doesn't know yet, often from new robot firmware. | Run `scripts/check-log.sh` to see which field. For capabilities, see [New firmware capabilities](#new-firmware-capabilities). |
| (unsupported) next to a device | The plugin doesn't support that model. Other Dyson products, such as cordless vacuums and the WashG1, always show this. | For a robot or purifier, run `scripts/setup.sh --upgrade`, and if it's still unsupported, report it. For other products, nothing: they don't appear in Home. |
| Support for Dyson Spot+Scrub Ai (RB05) is incomplete | The experimental-support notice. | Nothing: it appears at every start. |
| … unrecognised by this plugin, or Received unknown … fault | The robot sent something the plugin doesn't know yet. | Usually harmless. Report it if something breaks. |
| active fault | The robot has a fault, such as being stuck. | Check the robot and the MyDyson app, then clear the error. |
| RVC map … is out of date | The robot hasn't downloaded an edit you made in MyDyson. | Nothing: it syncs by itself. |
| MQTT client reconnecting | A short drop in the link to Dyson's cloud. | Nothing, unless it repeats for minutes. |
| Port … is already in use | Another program is using a Matterbridge port. | Quit it (an old Homebridge, or a second Matterbridge), then restart. |
| Commissioning failed | Pairing with Home failed. | Remove the robot from Home, restart Matterbridge, and add it again. |

Everyday commands:

| Command | What it does |
|---|---|
| `scripts/mb.sh status` | Shows whether Matterbridge is running. |
| `scripts/mb.sh restart` | Restarts it. |
| `scripts/mb.sh codes --bridge` | Prints the Matterbridge bridge's pairing code, for air purifiers. |
| `scripts/mb.sh logs` | Follows the log. |
| `scripts/mb.sh reinstall` | Rewrites the service for nvm's current Node 24. |

## New firmware capabilities

Each Dyson device tells MyDyson which features its firmware has, as a list of capability names. The plugin accepts only the names it knows, and if a device reports a new one, it rejects your whole device list. The robot then never appears. `scripts/check-log.sh` shows this as a "Dyson cloud reply" error ending in `capabilities[…] is not a valid enum value`.

To let the plugin accept the new names:

```bash
scripts/allow-capability.sh --from-log
```

It reads the capability names from the log, adds only the ones the plugin doesn't know, keeps a backup of the two plugin files it changes, and restarts Matterbridge. To preview the change first, add `--dry-run`. To undo it, run `scripts/allow-capability.sh --revert`.

A plugin update replaces the change. If the update still doesn't know the names, run the script again. Report the names upstream so a release includes them (see [Report a problem](#report-a-problem)).

## Remove Homebridge

If you followed the earlier Homebridge version of this kit, its homebridge-dyson-vis-nav plugin can't control a Spot+Scrub. If you only used Homebridge for the robot, remove it so it can't compete with Matterbridge.

1. In Home Settings, then Hubs & Bridges, remove the Homebridge bridges and any Dyson 360 Vis Nav tiles it added.
2. Remove the Homebridge service:

   ```bash
   NODE="$(nvm which 24)"; HB="$(dirname "$NODE")/hb-service"
   ```

   ```bash
   sudo "$NODE" "$HB" uninstall
   ```

3. Remove the packages:

   ```bash
   npm uninstall -g homebridge homebridge-config-ui-x homebridge-dyson-vis-nav
   ```

4. `~/.homebridge` still holds your MyDyson password in plain text. If you don't need its settings, delete that folder.

If you use Homebridge for other accessories, keep it, and remove only the plugin.

## Keep your details private

Don't share, sync, or upload these folders, and never commit them to this repository. They're specific to your home:

| Folder | What it holds |
|---|---|
| `~/.matterbridge` | Your MyDyson email and password in plain text (in `matterbridge-dyson-robot.config.json`), your Dyson session token, and the keys of your Matter pairings |
| `~/.mattercert` | Matter certificates |
| `~/Matterbridge` | Plugin data, including maps of your home |

`setup.sh` and `scripts/mb.sh protect` make `~/.matterbridge` and `~/.mattercert` readable by your account only.

The log isn't safe to share as is. The plugin logs your MyDyson token when you sign in, and Matterbridge prints Matter pairing codes, which let anyone on your network add your devices. Before you paste the log anywhere, run it through the redaction script and read the result:

```bash
scripts/redact-log.sh ~/Library/Logs/Matterbridge/matterbridge.log > ~/Desktop/matterbridge-redacted.log
```

## Report a problem

Spot+Scrub Ai support improves when owners share what their robot sends. To report a problem:

1. Run `scripts/doctor.sh` and note any FAIL or ERROR lines.
2. Make a redacted copy of the log (see above) and read it through.
3. Open an issue on [matterbridge-dyson-robot](https://github.com/thoukydides/matterbridge-dyson-robot/issues), and follow the plugin README's "Reporting Issues with Robot Vacuums" section.

## Credits and links

- [matterbridge-dyson-robot](https://github.com/thoukydides/matterbridge-dyson-robot) by Alexander Thoukydides, ISC license. Its README covers every setting and the Apple Home limitations.
- [Matterbridge](https://matterbridge.io) by Luligu, Apache 2.0 license.
- [nvm](https://github.com/nvm-sh/nvm).
- The structure of this guide is adapted from a Homebridge setup guide for the Dyson 360 Vis Nav by @Pong.

Written against Matterbridge 3.11.8, matterbridge-dyson-robot 1.14.6, and Node 24. It hasn't been tested on a Spot+Scrub Ai yet. Commands and messages may change in later versions.
