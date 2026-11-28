# Publish under Boobuh on GitHub

Local repo: `/Users/Shared/dev/ps4-android-tv-pro` on `main`. Remote: `git@github.com:Boobuh/ps4-android-tv-pro.git`.

## MCP (OAuth — opens browser)

Project uses GitHub’s **remote** MCP (not the old stdio PAT server):

```json
"github": { "url": "https://api.githubcopilot.com/mcp/" }
```

**Settings → MCP → github → Authenticate** — approve in the browser. Then the agent can call `create_repository` (`name=ps4-android-tv-pro`, `private=true`, `autoInit=false`) and you `git push` over SSH.

If OAuth never opens, use PAT + `bash scripts/github-publish-boobuh-repo.sh` (see `.env.github.example`).

## Manual (when web login works)

1. **Create the empty repo** (Boobuh): https://github.com/new  
   - Name: `ps4-android-tv-pro`  
   - Description: Baikal Pro Android TV fork (crashniels 6.15 + HDMI fixes)  
   - Do **not** add README/license (already in tree)

2. **Push** (from this directory):

   ```bash
   cd /Users/Shared/dev/ps4-android-tv-pro
   git push -u origin main
   ```

3. **Optional — mark as fork of upstream**  
   GitHub → repo → Settings → check relationship to [odiecay/android-tv-ps4](https://github.com/odiecay/android-tv-ps4), or use **Fork** on that repo and force-push this history into your fork.

4. **Remove old nested clone**  
   Delete any leftover `vendor/android-tv-ps4` inside `ps4-linux-pro` (already removed in the split). Use only this repo for Android TV work.

## ps4-linux-pro `safe.directory`

Shared paths (`/Users/Shared/dev/…`) may need:

```bash
git config --global --add safe.directory /Users/Shared/dev/ps4-linux-pro
git config --global --add safe.directory /Users/Shared/dev/ps4-android-tv-pro
```

Or per-command: `git -c safe.directory=/path/to/repo …`