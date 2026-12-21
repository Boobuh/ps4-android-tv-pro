#!/usr/bin/env python3
"""Layer docs/graph-discoveries.json onto graphify-out/graph.json.

Run after `graphify update .`. Idempotent: earlier finding nodes/edges are
replaced. Each finding links to the file nodes it concerns ("concerns"), and
to earlier findings it builds on ("follows").
Query: graphify explain "ATV loader needs drm.edid_firmware" --graph graphify-out/graph.json
"""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
GRAPH = ROOT / "graphify-out" / "graph.json"
SRC = ROOT / "docs" / "graph-discoveries.json"


def file_node_id(path: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", path.lower()).strip("_")


def main() -> None:
    g = json.loads(GRAPH.read_text())
    findings = json.loads(SRC.read_text())["findings"]
    g["nodes"] = [n for n in g["nodes"] if n.get("_origin") != "discovery"]
    g["links"] = [e for e in g["links"] if e.get("_origin") != "discovery"]
    # File nodes: bash/py carry metadata.kind=file; C/Java file nodes are labelled
    # with the basename and use the extension-less path as id.
    by_file = {}
    for n in g["nodes"]:
        sf = n.get("source_file") or ""
        if not sf:
            continue
        stem = sf.rsplit(".", 1)[0] if "." in sf.rsplit("/", 1)[-1] else sf
        if (n.get("metadata", {}).get("kind") == "file" or n["id"] in (file_node_id(sf), file_node_id(stem))
                or n.get("label") == sf.rsplit("/", 1)[-1]):
            by_file.setdefault(sf, n["id"])
    ids = {n["id"] for n in g["nodes"]}
    added_files = 0
    for f in findings:
        fid = "finding_" + f["id"].replace("-", "_")
        g["nodes"].append({
            "id": fid, "label": f["label"], "norm_label": f["label"].lower(),
            "_origin": "discovery", "file_type": "finding",
            "metadata": {k: f[k] for k in ("date", "status", "summary")},
            "source_file": "docs/graph-discoveries.json", "source_location": f["id"],
        })
        for path in f.get("files", []):
            target = by_file.get(path) or file_node_id(path)
            if target not in ids:
                g["nodes"].append({"id": target, "label": path, "norm_label": path.lower(),
                                   "_origin": "discovery", "file_type": "document",
                                   "metadata": {"kind": "file"}, "source_file": path,
                                   "source_location": "L1"})
                ids.add(target)
                by_file[path] = target
                added_files += 1
            g["links"].append({"source": fid, "target": target, "relation": "concerns",
                               "_origin": "discovery", "confidence": "EXTRACTED",
                               "confidence_score": 1.0, "source_file": "docs/graph-discoveries.json",
                               "weight": 1.0})
        for prev in f.get("follows", []):
            g["links"].append({"source": fid, "target": "finding_" + prev.replace("-", "_"),
                               "relation": "follows", "_origin": "discovery",
                               "confidence": "EXTRACTED", "confidence_score": 1.0,
                               "source_file": "docs/graph-discoveries.json", "weight": 1.0})
    GRAPH.write_text(json.dumps(g))
    print(f"discoveries: {len(findings)} findings, {added_files} non-code file nodes, "
          f"graph now {len(g['nodes'])} nodes / {len(g['links'])} edges")


if __name__ == "__main__":
    main()
