#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
if [ -z "${LUAU_COMPILE:-}" ]; then
	if command -v luau-compile >/dev/null 2>&1; then
		LUAU_COMPILE=$(command -v luau-compile)
	elif [ -x /tmp/luau-bin/luau-compile ]; then
		LUAU_COMPILE=/tmp/luau-bin/luau-compile
	fi
fi
LUA=${LUA:-lua5.4}

if ! command -v "$LUA" >/dev/null 2>&1; then
	echo "lua interpreter not found: $LUA" >&2
	exit 1
fi

echo "== compile plugin scripts =="
for f in \
	"$ROOT/theblack-don-live/service.luau" \
	"$ROOT/theblack-don-live/widget.luau" \
	"$ROOT/theblack-don-live/hover.luau" \
	"$ROOT/theblack-don-live/lib/twitch.luau" \
	"$ROOT/theblack-don-live/lib/kick.luau" \
	"$ROOT/theblack-don-live/lib/youtube.luau" \
	"$ROOT/theblack-don-live/lib/youtube_feed.luau" \
	"$ROOT/theblack-don-live/lib/platforms.luau" \
	"$ROOT/theblack-don-live/lib/schedule.luau" \
	"$ROOT/theblack-don-live/lib/icons.luau"
do
	if [ -n "${LUAU_COMPILE:-}" ] && [ -x "$LUAU_COMPILE" ]; then
		"$LUAU_COMPILE" "$f" >/dev/null
	else
		"$LUA" -e "assert(loadfile([[$f]]))"
	fi
	echo "compiled $f"
done

echo "== unit tests =="
cd "$ROOT/tests"
"$LUA" test_twitch.luau
"$LUA" test_kick.luau
"$LUA" test_youtube.luau
"$LUA" test_youtube_feed.luau
"$LUA" test_platforms.luau
"$LUA" test_schedule.luau
"$LUA" test_icons.luau

echo "== live check against Twitch =="
python3 - <<'PY'
import json, urllib.request

def gql(login):
    body = json.dumps({
        "query": 'query { user(login: "%s") { id login displayName profileImageURL(width: 300) stream { id title type viewersCount createdAt game { name } } } }' % login
    }).encode()
    req = urllib.request.Request(
        "https://gql.twitch.tv/gql",
        data=body,
        headers={
            "Client-Id": "kimne78kx3ncx6brgo4mv6wki5h1ko",
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=20) as res:
        return json.loads(res.read().decode())

don = gql("theblack_don")
user = don["data"]["user"]
assert user["login"] == "theblack_don"
assert user["profileImageURL"].startswith("https://")
live = user["stream"] is not None
print("theblack_don live:" , live)
print("profile:", user["profileImageURL"])
if live:
    print("title:", user["stream"].get("title"))
    print("viewers:", user["stream"].get("viewersCount"))

kai = gql("kaicenat")
print("kaicenat live:", kai["data"]["user"]["stream"] is not None)
print("gql live check ok")
PY

echo "== html fallback markers =="
python3 - <<'PY'
import urllib.request
req = urllib.request.Request(
    "https://www.twitch.tv/theblack_don",
    headers={"User-Agent": "Mozilla/5.0"},
)
with urllib.request.urlopen(req, timeout=20) as res:
    html = res.read().decode("utf-8", "replace")
print("channel page bytes", len(html))
print("isLiveBroadcast true", '"isLiveBroadcast":true' in html)
print("og:image", "og:image" in html)
assert "og:image" in html
print("html fallback markers ok")
PY

echo "== live check against Kick =="
python3 - <<'PY'
import json, urllib.request
req = urllib.request.Request(
    "https://kick.com/api/v2/channels/theblackdon",
    headers={
        "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) IsTheDonLive/1.1",
        "Accept": "application/json",
    },
)
with urllib.request.urlopen(req, timeout=20) as res:
    data = json.loads(res.read().decode())
assert data.get("slug") == "theblackdon"
ls = data.get("livestream")
live = isinstance(ls, dict) and ls.get("is_live") is True
print("theblackdon kick live:", live)
if live:
    print("title:", ls.get("session_title"))
    print("viewers:", ls.get("viewer_count"))
print("kick live check ok")
PY

echo "== live check against YouTube =="
python3 - <<'PY'
import urllib.request
req = urllib.request.Request(
    "https://www.youtube.com/@TheBlackDon/live",
    headers={
        "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) IsTheDonLive/1.1",
        "Accept-Language": "en-US,en;q=0.9",
    },
)
with urllib.request.urlopen(req, timeout=20) as res:
    html = res.read().decode("utf-8", "replace")
print("youtube live page bytes", len(html))
print("isLive true", '"isLive":true' in html)
assert "TheBlackDon" in html or "UCrQTCWlRKkDPFW9eympklkQ" in html
print("youtube live check ok")
PY

echo "== latest regular YouTube video =="
python3 - <<'PY'
import urllib.request
req = urllib.request.Request(
    "https://www.youtube.com/@TheBlackDon/videos",
    headers={
        "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) IsTheDonLive/1.1",
        "Accept-Language": "en-US,en;q=0.9",
    },
)
with urllib.request.urlopen(req, timeout=20) as res:
    html = res.read().decode("utf-8", "replace")
assert "TheBlackDon" in html or "UCrQTCWlRKkDPFW9eympklkQ" in html
assert '"lockupViewModel"' in html
print("youtube videos page bytes", len(html))
print("youtube videos page ok")
PY

echo "== compose icons =="
AVATAR="$ROOT/previews/avatar.png"
mkdir -p "$ROOT/previews"
python3 - <<PY
import json, urllib.request, pathlib
body = json.dumps({
    "query": 'query { user(login: "theblack_don") { profileImageURL(width: 300) } }'
}).encode()
req = urllib.request.Request(
    "https://gql.twitch.tv/gql",
    data=body,
    headers={
        "Client-Id": "kimne78kx3ncx6brgo4mv6wki5h1ko",
        "Content-Type": "application/json",
    },
    method="POST",
)
with urllib.request.urlopen(req, timeout=20) as res:
    url = json.loads(res.read().decode())["data"]["user"]["profileImageURL"]
path = pathlib.Path("$AVATAR")
urllib.request.urlretrieve(url, path)
print("saved", path, "from", url)
PY
python3 "$ROOT/theblack-don-live/compose.py" \
	--src "$AVATAR" \
	--offline "$ROOT/previews/icon-offline.png" \
	--live "$ROOT/previews/icon-live.png" \
	--size 64
python3 "$ROOT/tests/test_compose.py" "$AVATAR" "$ROOT/previews/icon-offline.png" "$ROOT/previews/icon-live.png"

echo "== manifest =="
python3 - <<PY
import tomllib, pathlib, json
root = pathlib.Path("$ROOT/theblack-don-live")
manifest = tomllib.loads((root / "plugin.toml").read_text())
assert manifest["id"] == "caleb/theblack-don-live"
assert manifest["name"] == "IsTheDonLive"
assert manifest["plugin_api"] == 48
assert manifest["version"] == "1.2.0"
assert root.name == "theblack-don-live"
assert any(w["id"] == "widget" for w in manifest["widget"])
assert any(s["id"] == "checker" for s in manifest["service"])
assert any(p["id"] == "hover" for p in manifest["panel"])
interval = next(s for s in manifest["setting"] if s["key"] == "check_interval_seconds")
assert interval["default"] == 60
assert interval["min"] == 30
assert interval["max"] == 300
platform = next(s for s in manifest["setting"] if s["key"] == "platform")
assert platform["type"] == "select"
assert platform["default"] == "twitch"
assert [opt["value"] for opt in platform["options"]] == ["twitch", "kick", "youtube"]
assert "setting" not in manifest["widget"][0]
translations = json.loads((root / "translations/en.json").read_text())
assert translations["title"] == "IsTheDonLive"
assert "hover.hint" not in translations
assert translations["hover.offline_on"] == "{platform} is offline"
widget = (root / "widget.luau").read_text()
hover = (root / "hover.luau").read_text()
assert 'noctalia.runAsync({ "xdg-open"' in widget
assert "platforms.clickUrl" in widget
assert "preferredPlatform()" in widget
assert 'noctalia.getConfig("platform")' in widget
assert "platforms.ORDER" not in widget
assert "latestYoutube" in hover
assert 'noctalia.runAsync({ "xdg-open"' in hover
assert "platformButton(\"twitch\")" in hover
assert "platformButton(\"kick\")" in hover
assert "platformButton(\"youtube\")" in hover
assert "justify = \"space_between\"" in hover
assert "ui.spacer({ flexGrow = 1 })" in hover
assert "size = 32" in hover
assert "fontSize = 15" in hover
assert "viewerCount" in hover
assert "translateY" in hover
assert "hover.hint" not in hover
assert "opacity = live and 1 or 0.45" in hover
assert "function openTwitch()" in hover
assert "function openKick()" in hover
assert "function openYouTube()" in hover
print("manifest and translations ok")
PY

echo "all tests passed"
