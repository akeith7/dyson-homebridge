# Dyson 360 Vis Nav in Apple Home with Homebridge: Mac setup guide

Your Dyson 360 Vis Nav shows up in the Apple Home app as a real robot vacuum, not a switch. Homebridge runs on a Mac at home and passes it to Home over Matter, using the free [homebridge-dyson-vis-nav](https://www.npmjs.com/package/homebridge-dyson-vis-nav) plugin.

- Start, pause, and send it back to the dock from Home or Control Center.
- Clean single rooms, using the rooms you set up in the MyDyson app.
- Pick a cleaning mode: Auto, Quick, Quiet, or Max.
- See battery level, charging state, and errors such as "stuck."
- Use Siri: "Hey Siri, start the vacuum" or "Hey Siri, send the vacuum to its dock."

This guide also lists the problems that came up in a real install and how each was fixed, which the plugin's own README doesn't cover. Steps 1 to 3 are automated by `scripts/setup.sh`. Steps 4 to 6 happen in the Homebridge UI and the Home app.

## Before you start

| You need | Why |
|---|---|
| A Mac that stays on at home | Homebridge has to be running for Home to reach the vacuum. |
| Node.js 22, 24, or 26 | The versions the plugin supports. This guide uses Node 24. |
| Homebridge 2.4.0 or later | Earlier versions have no Matter robot vacuums. |
| iOS, iPadOS, or tvOS 18.4 or later | On every device that should control it, including your home hub. |
| The vacuum added to your MyDyson account | The plugin signs in to the same account. |
| An admin password for the Mac | Two steps use `sudo`. |
| [nvm](https://github.com/nvm-sh/nvm#installing-and-updating) | Installs and switches Node.js versions. |

Keep the Mac from sleeping while it's plugged in, or the vacuum drops out of Home. `setup.sh` does this for you:

```bash
sudo pmset -c sleep 0
```

## Steps 1 to 3: Run the setup script

From this repository's folder:

```bash
scripts/setup.sh
```

It's safe to run again. It skips anything already done, asks for your password when it needs `sudo`, and prints each command before it runs it. To see the commands without running them, add `--dry-run`.

| Option | What it does |
|---|---|
| `--node 22` or `--node 26` | Uses another supported Node.js version instead of 24. |
| `--upgrade` | Reinstalls Homebridge, the UI, and the plugin at their latest versions. |
| `--fix-nvm-dir` | Repairs a stale `NVM_DIR` line in `~/.zshrc`, keeping a backup. |
| `--skip-sleep` | Leaves the Mac's sleep setting alone. |
| `--skip-permissions` | Leaves `config.json` readable by other accounts. |

The rest of this section explains what the script does, so you can do it by hand or fix it if something goes wrong.

### Step 1: Install Node.js 24

Install Node 24 with nvm and make it the default. Check first:

```bash
node -v
```

If it doesn't print v22, v24, or v26:

```bash
nvm install 24 && nvm alias default 24
```

If nvm fails with "Permission denied" on a folder that doesn't exist, your shell profile points nvm at the wrong place, often left over from an old Mac. Check the `NVM_DIR` line in `~/.zshrc` and set it to `export NVM_DIR="$HOME/.nvm"`, then open a new terminal. `setup.sh` warns about this, and `setup.sh --fix-nvm-dir` fixes it.

If you also have Node from Homebrew (`which -a node` lists `/opt/homebrew/bin/node`), keep that in mind for Step 2. Commands run with `sudo` can pick up Homebrew's older Node instead of nvm's, and the Homebridge UI then crashes on start. You don't have to uninstall it: Step 2 shows how to name the right Node.

### Step 2: Install Homebridge as a service

Install Homebridge and its web UI:

```bash
npm install -g --unsafe-perm homebridge@latest homebridge-config-ui-x@latest
```

Then install the background service. Name nvm's Node 24 explicitly. A plain `sudo hb-service install` can register the service with Homebrew's Node instead, even if `node -v` shows 24 in your terminal.

```bash
NODE="$(nvm which 24)"; HB="$(dirname "$NODE")/hb-service"
```

```bash
sudo "$NODE" "$HB" install
```

Check that it's running: open <http://localhost:8581>, or run `scripts/hb.sh status`. The first time you open the UI, it asks you to create an admin login.

If the UI never comes up and `~/.homebridge/homebridge.log` shows `ERR_REQUIRE_ESM` with Node.js v21 (or any version earlier than 22), the service is on the wrong Node. Remove it and install it again, which `scripts/hb.sh reinstall` does for you. Your settings in `~/.homebridge` are kept.

On macOS, restarting the service also needs `sudo`, with Node named the same way. Use `scripts/hb.sh restart`, or the restart button in the UI.

### Step 3: Install the plugin

Install it with npm, into the same Node 24 as Homebridge. On macOS, `hb-service add` answers "Plugin management is not supported on your platform," so you can't use it here.

```bash
npm install -g homebridge-dyson-vis-nav
```

You can also install it from the Homebridge UI: choose Plugins, search for homebridge-dyson-vis-nav, and choose Install. Then restart Homebridge. The log should show `Loaded plugin: homebridge-dyson-vis-nav`.

## Step 4: Sign in to MyDyson and turn on Matter for the plugin

Turn on Matter for the plugin's own child bridge only. The main Homebridge bridge doesn't need it: it has no robot vacuum on it, so pairing it adds an empty bridge to Home that's easy to add by mistake.

1. Open <http://localhost:8581> (or run `scripts/hb.sh ui`) and go to Plugins, then the plugin's Settings.
2. In the MyDyson Account box, enter the email and password you use in the MyDyson app, then click Request code.
3. Enter the code Dyson emails you, then save.
4. Open the ⋮ menu next to the plugin, choose Bridge Settings, turn on the child bridge, and enable Matter for it. Save.
5. Restart Homebridge.
6. Run `scripts/hb.sh protect`. Your MyDyson password is now in `config.json` in plain text, and this makes the file readable by your account only.

The log should then show the robot, its battery, and its rooms, ending with `Submitted <your robot's name> to Homebridge as a standalone Matter robot vacuum cleaner`. Under it is a block called "Commissioning codes" with the vacuum's own pairing code. `scripts/check-log.sh` confirms each of these.

## Step 5: Add the vacuum to the Home app

Add the vacuum itself, using its own pairing code. Apple doesn't accept robot vacuums through a bridge, so Homebridge publishes the vacuum as a separate Matter device.

To print the vacuum's code from the log (and not the main bridge's code from the top of the log):

```bash
scripts/hb.sh codes
```

In Home, tap Add (+), then Add Accessory, then More options. Several tiles with similar names appear. With the default names, they are:

| Tile | What it is | Add it? |
|---|---|---|
| Dyson 360 Vis Nav™ (with ™) | The vacuum, as a Matter robot vacuum | Yes |
| Dyson 360 Vis Nav (no ™) | The child bridge's Matter side. It has nothing on it. | No |
| Dyson 360 Vis Nav plus 4 characters | The child bridge's HomeKit side | No |
| Homebridge plus 4 characters | Your main Homebridge bridge | Only for other Homebridge devices |

Tap the tile with ™, or enter the vacuum's Manual Code from `scripts/hb.sh codes`. Choose a room and a name, and the vacuum appears as a robot vacuum tile.

If you paired a bridge and can't find the vacuum, you added a bridge with no vacuum on it. Remove it in Home Settings, then Hubs & Bridges, and add the ™ tile instead.

## Step 6: Match room names between MyDyson and Home

Give each room the same name in the MyDyson app and in Home. The Home app has no setting to link the vacuum's rooms to Home rooms. It lists the rooms by the names the vacuum gives them, so matching names keep the two lined up.

1. In Home, look at your room list. Note any room the vacuum cleans that isn't there, and any two rooms with the same name.
2. Rename rooms in MyDyson or in Home so each room the vacuum cleans has one exact match. Add a room in Home for any that's missing, such as a bathroom.
3. After renaming a room in MyDyson, restart the plugin's child bridge (Plugins, ⋮, Restart). The plugin reads room names when it starts, not live.
4. Check the log, or run `scripts/check-log.sh`. It lists the maps and rooms it sends to Home, for example `Service Area: 1 map, 4 areas`.

Renaming a room keeps the vacuum paired, and keeps each room in its place in Home. If the vacuum has two maps with the same rooms, Home shows both sets. Delete or merge the extra map in MyDyson to tidy that up.

Renaming a Home room also changes Siri commands for its devices ("turn off the bedroom lights"). Devices whose names start with the old room name show their full names afterward.

## Troubleshooting

Run `scripts/doctor.sh` first. It checks the Mac, Node.js, Homebridge, the service, and file permissions, then reads the log and explains any of the messages below. To check only the log, run `scripts/check-log.sh`.

The log is at `~/.homebridge/homebridge.log`, and the UI's Logs page shows it too. Most of these messages are normal.

| What you see | What it means | What to do |
|---|---|---|
| `ERR_REQUIRE_ESM`, UI not running | The service runs on a Node earlier than 22. | Run `scripts/hb.sh reinstall` (Step 2). |
| Plugin management is not supported on your platform | `hb-service add` doesn't work on macOS. | Install with npm (Step 3). |
| This command must be executed using sudo on macOS | Restarting the service needs admin rights. | Run `scripts/hb.sh restart`, or use the UI's restart button. |
| Home sends Resume and the log says `CommandInvalidInState` | The vacuum is recharging in the middle of a clean (Dyson's FullCleanCharging). | Nothing: it carries on by itself. To start over, choose Return to Dock first. |
| Stuck (65): Robot cannot recover from a drop | A wheel went over an edge, such as a step or rug. | Put it back on flat floor or the dock and clear the error. |
| Keepalive timeout, then Device is responding again | A short drop in the link to Dyson's cloud. | Nothing, if it reconnects within seconds. |
| RVC map … is out of date | The vacuum hasn't downloaded an edit you made in MyDyson. | Nothing: it syncs by itself. Home already shows the new names. |
| mDNS messages on interface utun… cannot be sent | Matter can't announce over a VPN tunnel. | Nothing: your home network is unaffected. |
| bridge.bind is not set | A tip to save CPU, not an error. | Optional. |
| Old room names still in Home | The plugin reads names only at start. | Restart the child bridge, then reopen Home. |

## Keep your details private

Don't share, sync, or upload your `~/.homebridge` folder, and never commit it to this repository. Share this guide or the plugin's link instead. The folder is specific to your home and holds:

- Your MyDyson email and password, in plain text, in `config.json` and in each backup of it under `backups/`
- A Dyson session token, in the plugin's `persist` folder
- Your Homebridge UI login and its signing key (`auth.json`, `.uix-secrets`)
- HomeKit PINs and Matter pairing codes, which let anyone on your network add your devices
- Your vacuum's serial number and the maps of your home, in the plugin's `cleans` folder

The log has no passwords or tokens, but it does print pairing codes and the serial number. Before you paste it anywhere, such as a bug report, run it through the redaction script and read the result:

```bash
scripts/redact-log.sh ~/.homebridge/homebridge.log > ~/Desktop/homebridge-redacted.log
```

These files are readable by every user account on the Mac. `setup.sh` and `scripts/hb.sh protect` limit `config.json` to your own account with `chmod 600 ~/.homebridge/config.json`.

## Credits and links

- [homebridge-dyson-vis-nav](https://www.npmjs.com/package/homebridge-dyson-vis-nav) by Oliver Rummeyer, ISC license. Its README covers settings, clean maps, and everyday use. Report plugin bugs on its issues page.
- [Homebridge](https://homebridge.io) and [nvm](https://github.com/nvm-sh/nvm).
- Adapted from a Mac setup guide by @Pong (December 20, 2026), written from a real install with Homebridge 2.6.0, plugin 1.5.0, and Node 24. Commands and messages may change in later versions.
