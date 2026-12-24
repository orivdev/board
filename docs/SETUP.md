# Set up Oriv Board

## 1. Keep the Board running

Put `oriv-board` somewhere on the always-on machine, such as `~/.local/bin`, and run `oriv-board connect <T3 Code address>` once. T3 Code opens a page where you approve it.

On a Mac, save this as `~/Library/LaunchAgents/dev.oriv.board.plist` with your own paths, then run `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.oriv.board.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>dev.oriv.board</string>
  <key>ProgramArguments</key><array><string>/Users/you/.local/bin/oriv-board</string><string>serve</string></array>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/Users/you/.local/bin:/opt/homebrew/bin:/usr/bin:/bin</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict></plist>
```

`PATH` must include `claude`, `codex` or `agy` for summaries, `gh` for pull requests, and `oriv-layer` for the job queue. Each is optional.

On Linux, run `oriv-board serve` as a systemd user service.

## 2. Reach it from other devices

The Board never listens on the network itself. Pick one or both:

**Tailscale**

```sh
tailscale serve --bg --https=8443 http://127.0.0.1:4777
```

In the app, the address is `<machine>.<tailnet>.ts.net:8443`.

**iCloud**

Build the apps with your own Apple developer team (next section). Open Oriv Board on a Mac that reaches the Board, and in Settings switch on "Pass messages on for my iPhone". Keep the app open there. On the iPhone, choose "Through iCloud".

To set up a Mac nobody is sitting at:

```sh
open --env ORIV_BOARD_PAIR="http://127.0.0.1:4777|$(oriv-board pair | head -1)" --env ORIV_BOARD_RELAY=1 -a "Oriv Board"
```

## 3. Build the apps

For the simulator, or a Mac without the iCloud link, `scripts/check.sh` is enough.

For your own devices:

1. At developer.apple.com, make an App ID with iCloud (CloudKit) and Push Notifications, and an iCloud container.
2. Register your devices, including each Mac.
3. Run `ORIV_TEAM=<team id> ORIV_APP_ID=<your app id> ORIV_CLOUD_CONTAINER=iCloud.<yours> scripts/build-signed.sh`.

The apps are in `build/signed-mac` and `build/signed-ios`.

## Remove it

Delete the LaunchAgent, `~/.oriv-board` and the apps, and remove "Oriv Board" from the connections in T3 Code.
