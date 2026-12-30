# IsTheDonLive

IsTheDonLive is a Noctalia plugin that shows whether Twitch channel [theblack_don](https://www.twitch.tv/theblack_don) is live.

Requires Noctalia plugin API 48 or newer (Noctalia v5.5.0+).

The product name is **IsTheDonLive**. The plugin folder in this directory is `theblack-don-live`. Noctalia identifies the plugin by the internal id `caleb/theblack-don-live`, and it loads the plugin from the folder named after the part of that id following the slash. Config keys and the widget type below must stay exact.

## What it does

- Checks Twitch on a timer and shows one bar icon.
- When he is not live, the icon is a grayed-out circular crop of his Twitch profile picture.
- When he is live, the icon is that profile picture in color, with a Twitch-style red **LIVE** banner.
- Left click opens `https://www.twitch.tv/theblack_don` in the default browser (`xdg-open`). When the latest status is live, that click opens the stream. When he is offline, the same click opens the channel.
- Right click checks now.
- Hover shows live/offline status, and the stream title, category, and viewer count while live.

The default check interval is **60 seconds**. The plugin also checks when the machine comes online and after resume from sleep.

## Live status without Twitch API secrets

The plugin does **not** ask for a Twitch client secret, OAuth token, or Helix API key.

It asks Twitch's public GraphQL endpoint (`https://gql.twitch.tv/gql`) whether `theblack_don` currently has a live stream, and reads the channel profile picture URL from the same response. That request uses the public Client-ID that twitch.tv itself ships in the browser. It is not a user credential.

If GraphQL fails, the plugin falls back to the public channel page and treats `"isLiveBroadcast":true` as live.

## Requirements

- Noctalia v5.5.0 or newer
- `python3` on `PATH` (standard library only; used to gray out the profile picture and draw the LIVE banner)
- `xdg-open` on `PATH` for left click (`xdg-utils` on Arch)

No Twitch developer application is required.

## Install

Add this repository as a git source, then enable the plugin:

```sh
noctalia msg plugins source add isthedonlive git https://github.com/calebwarta-dev/IsTheDonLive.git
noctalia msg plugins enable caleb/theblack-don-live
```

On Noctalia KWE, use `noctalia-kwe` in place of `noctalia`.

You can also clone the repository and copy the plugin folder into Noctalia's local plugin directory. The destination folder name must stay `theblack-don-live`:

```sh
git clone https://github.com/calebwarta-dev/IsTheDonLive.git
cd IsTheDonLive
mkdir -p ~/.local/share/noctalia/plugins
cp -a theblack-don-live ~/.local/share/noctalia/plugins/theblack-don-live
```

If you already have a checkout, run the `mkdir` and `cp` commands from the repository root, which contains the `theblack-don-live/` plugin folder.

If `XDG_DATA_HOME` is set, use `$XDG_DATA_HOME/noctalia/plugins/` instead.

Enable IsTheDonLive and add the bar icon. In Settings → Plugins the plugin appears as IsTheDonLive. To configure it by hand, put this in `~/.config/noctalia/config.toml`. The values `caleb/theblack-don-live` and `caleb/theblack-don-live:widget` are internal ids and must stay exact. The widget instance name `don-live` is yours to choose:

```toml
[plugins]
enabled = ["caleb/theblack-don-live"]

[widget.don-live]
type = "caleb/theblack-don-live:widget"

[bar.default]
# Keep your existing widgets; add this where you want it.
end = ["don-live"]
```

You can also point Noctalia at this checkout. The path must be the repository root, which contains the `theblack-don-live` plugin folder:

```sh
noctalia msg plugins source add isthedonlive path /absolute/path/to/IsTheDonLive
noctalia msg plugins enable caleb/theblack-don-live
```

Reload Noctalia, or run `noctalia msg config reload` if your build uses that command. Confirm with `noctalia msg plugins list`.

## Settings

These keys live under the internal plugin id:

```toml
[plugin_settings."caleb/theblack-don-live"]
check_interval_seconds = 60
notify_when_live = false
```

- `check_interval_seconds` — 30 to 300. Default 60.
- `notify_when_live` — notify when a check finds him live after he was offline. Default off.

You can also change these under Settings → Plugins, gear on IsTheDonLive.

## Cache

The profile picture and the two composed icons are stored in the plugin data directory (`pluginDataDir`), not in the plugin folder. Noctalia needs a local image path for bar icons, so the picture is downloaded once and reused until Twitch reports a new URL.
