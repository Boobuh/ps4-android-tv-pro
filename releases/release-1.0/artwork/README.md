# PS4 shell presentation (`sce_sys`)

| File | Role |
|------|------|
| `icon0.png` | **Library tile** — what you see in the app list (not PS3-style highlight wallpaper). |
| **`pic0.png`** → PKG `sce_sys/pic0.png` | **Launch / open** splash metadata (840×512 strip); pairs with the first frames when the app starts. |
| **`pkg-launch-backdrop.png`** / `pic1.png` | Full-frame branded source art; release maps **`pic0`** from here (legacy blue Android TV look). |
| **`pic1-orbis-menu.png`** | Optional extra `sce_sys/pic1.png` source — **not** a PS4 “highlight preview” (there is no PS3 XMB wall/music on browse). |
| `snd0.at9` | PKG menu audio slot if present — **do not expect list-preview music** on PS4 library navigation. |

**Installer slideshow** when the app runs uses `slide-0.png` … `slide-3.png` (`build-slides.py`).  
Menu tooling **never** writes those slides.

Regenerate Orbis menu + launch strip:

```bash
python3 releases/release-1.0/artwork/build-menu-assets.py
# Force re-download wallpaper: ATV_REFRESH_MENU_ART=1 ...
```

Docker release copies pinned `pic1-orbis-menu.png` unless it is missing or `ATV_REFRESH_MENU_ART=1`.

### Selection music (`snd0.at9`)

```bash
bash scripts/android-tv-encode-snd0.sh
```

Place `PS4_at9tool.exe` under `build/android-tv-deps/at9/` or set `ATV_AT9_TOOL`.