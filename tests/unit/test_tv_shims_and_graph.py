"""Tests for the TV shortcut apps (apps/tv-shims) and the graph discoveries merge."""
from __future__ import annotations

import importlib.util
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHIMS = ROOT / "apps" / "tv-shims"
PKG_RE = re.compile(r"^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$")
RGB_RE = re.compile(r"^\d{1,3},\d{1,3},\d{1,3}$")


def _targets():
    rows = []
    for ln in (SHIMS / "targets.tsv").read_text().splitlines():
        if not ln.strip() or ln.startswith("#"):
            continue
        rows.append(ln.split("\t"))
    return rows


def test_targets_rows_have_five_tab_separated_fields():
    for row in _targets():
        assert len(row) == 5, row


def test_targets_packages_and_colours_valid():
    seen = set()
    for shim, label, target, rgb, bg in _targets():
        assert PKG_RE.match(shim) and shim.startswith("org.androidtvps4.tvshim."), shim
        assert PKG_RE.match(target), target
        assert label.strip() == label and label, label
        for c in (rgb, bg):
            assert RGB_RE.match(c) and all(0 <= int(v) <= 255 for v in c.split(",")), c
        assert shim not in seen, f"duplicate shim {shim}"
        seen.add(shim)


def test_build_uses_space_safe_paths():
    src = (SHIMS / "build.sh").read_text()
    # "Hill Climb Racing" broke unquoted $label paths.
    assert 'W="$T/${pkg##*.}"' in src
    assert "tr -d ' '" in src
    assert "--out \"$OUT\"" in src


def test_build_loop_reads_targets_on_fd3():
    # apksigner (java) inside the loop ate the next row from stdin.
    src = (SHIMS / "build.sh").read_text()
    assert "<&3; do" in src
    assert "done 3< <(grep -v '^#' apps/tv-shims/targets.tsv)" in src


def test_docker_heredoc_builders_are_noninteractive():
    for p in (SHIMS / "build.sh", SHIMS / "fetch-icons.sh",
              ROOT / "scripts" / "android-tv-cec-modules-build.sh",
              ROOT / "scripts" / "android-tv-kernel-neocine-android-build.sh"):
        s = p.read_text()
        if "bash -s <<" in s:
            assert re.search(r"docker run[^\n]*\s-i(\s|$)", s), f"{p.name}: heredoc needs docker run -i"
            assert "DEBIAN_FRONTEND=noninteractive" in s, f"{p.name}: apt/debconf would eat the heredoc"


def test_shim_manifest_template_is_leanback_launcher():
    m = (SHIMS / "AndroidManifest.xml.in").read_text()
    for needle in ("android.intent.category.LEANBACK_LAUNCHER", 'android:banner="@drawable/banner"',
                   '<meta-data android:name="target" android:value="@TARGET@"/>', "Theme.NoDisplay"):
        assert needle in m, needle


def test_shim_activity_launches_target_and_finishes():
    j = (SHIMS / "src" / "org" / "androidtvps4" / "tvshim" / "Launch.java").read_text()
    assert "getLaunchIntentForPackage(target)" in j
    assert "finish();" in j


def _load_graph_tool():
    spec = importlib.util.spec_from_file_location("gad", ROOT / "scripts" / "graph-add-discoveries.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_graph_discoveries_merge_is_idempotent(tmp_path, monkeypatch):
    mod = _load_graph_tool()
    graph = {"nodes": [{"id": "releases_release_1_0_runtime_init", "label": "runtime/init",
                        "source_file": "releases/release-1.0/runtime/init", "metadata": {"kind": "file"}}],
             "links": []}
    disc = {"findings": [{"id": "x-1", "label": "X", "date": "2026-12-27", "status": "ok", "summary": "s",
                          "files": ["releases/release-1.0/runtime/init", "docs/NEW.md"]},
                         {"id": "x-2", "label": "Y", "date": "2026-12-27", "status": "ok", "summary": "s",
                          "files": [], "follows": ["x-1"]}]}
    (tmp_path / "graphify-out").mkdir()
    (tmp_path / "docs").mkdir()
    gpath = tmp_path / "graphify-out" / "graph.json"
    gpath.write_text(json.dumps(graph))
    (tmp_path / "docs" / "graph-discoveries.json").write_text(json.dumps(disc))
    monkeypatch.setattr(mod, "GRAPH", gpath)
    monkeypatch.setattr(mod, "SRC", tmp_path / "docs" / "graph-discoveries.json")
    mod.main()
    first = json.loads(gpath.read_text())
    mod.main()
    second = json.loads(gpath.read_text())
    assert len(first["nodes"]) == len(second["nodes"]) == 4  # file + 2 findings + new doc node
    assert len(first["links"]) == len(second["links"]) == 3
    concerns = {(l["source"], l["target"]) for l in second["links"] if l["relation"] == "concerns"}
    assert ("finding_x_1", "releases_release_1_0_runtime_init") in concerns, "must link to the existing file node"


def test_repo_discoveries_reference_real_files():
    disc = json.loads((ROOT / "docs" / "graph-discoveries.json").read_text())
    ids = {f["id"] for f in disc["findings"]}
    assert len(ids) == len(disc["findings"]), "duplicate finding ids"
    for f in disc["findings"]:
        for prev in f.get("follows", []):
            assert prev in ids, f"{f['id']} follows unknown {prev}"
