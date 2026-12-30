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

if [ -z "${LUAU_COMPILE:-}" ] || [ ! -x "$LUAU_COMPILE" ]; then
	echo "luau-compile not found; set LUAU_COMPILE to the compiler path" >&2
	exit 1
fi
if ! command -v "$LUA" >/dev/null 2>&1; then
	echo "lua interpreter not found: $LUA" >&2
	exit 1
fi

echo "== compile plugin scripts =="
for f in \
	"$ROOT/theblack-don-live/service.luau" \
	"$ROOT/theblack-don-live/widget.luau" \
	"$ROOT/theblack-don-live/lib/twitch.luau" \
	"$ROOT/theblack-don-live/lib/schedule.luau" \
	"$ROOT/theblack-don-live/lib/icons.luau"
do
	"$LUAU_COMPILE" "$f" >/dev/null
	echo "compiled $f"
done

echo "== unit tests =="
cd "$ROOT/tests"
"$LUA" test_twitch.luau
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
assert manifest["version"] == "1.0.1"
assert root.name == "theblack-don-live"
assert any(w["id"] == "widget" for w in manifest["widget"])
assert any(s["id"] == "checker" for s in manifest["service"])
interval = next(s for s in manifest["setting"] if s["key"] == "check_interval_seconds")
assert interval["default"] == 60
assert interval["min"] == 30
assert interval["max"] == 300
translations = json.loads((root / "translations/en.json").read_text())
assert translations["title"] == "IsTheDonLive"
assert "opens the stream" in translations["tooltip.hint_live"]
widget = (root / "widget.luau").read_text()
assert 'noctalia.runAsync({ "xdg-open"' in widget
assert "twitch.clickUrl" in widget
assert "latestIsLive()" in widget
print("manifest and translations ok")
PY

echo "all tests passed"
