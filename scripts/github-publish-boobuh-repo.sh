#!/usr/bin/env bash
# Create Boobuh/ps4-android-tv-pro (private) via GitHub API + push main (SSH).
# Same credentials as .cursor/mcp.json → github-ps4-android-tv MCP server.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${PS4_ANDROID_TV_ENV:-$ROOT/.env.github}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE — copy .env.github.example and set GITHUB_PERSONAL_ACCESS_TOKEN" >&2
  exit 1
fi

# shellcheck disable=SC1090
source <(
  python3 - "$ENV_FILE" <<'PY'
import shlex
import sys
from pathlib import Path

vals: dict[str, str] = {}
for line in Path(sys.argv[1]).read_text(errors="replace").splitlines():
    line = line.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    k, _, v = line.partition("=")
    vals[k.strip()] = v.strip().strip('"').strip("'")
token = vals.get("GITHUB_PERSONAL_ACCESS_TOKEN") or vals.get("GITHUB_TOKEN") or ""
if not token:
    raise SystemExit("GITHUB_PERSONAL_ACCESS_TOKEN not set in env file")
print(f"export GITHUB_TOKEN={shlex.quote(token)}")
PY
)

REPO_NAME="ps4-android-tv-pro"
API="https://api.github.com"

if curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$API/repos/Boobuh/$REPO_NAME" >/dev/null 2>&1; then
  echo "Repository Boobuh/$REPO_NAME already exists."
else
  echo "Creating private repo Boobuh/$REPO_NAME ..."
  curl -fsSL -X POST -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
    "$API/user/repos" \
    -d "{\"name\":\"$REPO_NAME\",\"private\":true,\"description\":\"Baikal Pro Android TV fork\",\"has_issues\":true,\"has_wiki\":false}" \
    | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('html_url','created'))"
fi

cd "$ROOT"
git push -u origin main

echo "Done: https://github.com/Boobuh/$REPO_NAME (private)"