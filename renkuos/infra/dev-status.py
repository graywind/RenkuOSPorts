#!/usr/bin/env python3
"""Build the dev status surface (status.json + index.html) from build manifests.

Reads:
  <root>/status/manifests/**/manifest.json   (pulled from the build VM)
  <root>/arm64/repo.info, repo.sha256, packages/
Writes:
  <root>/status.json   (the contract; schema_version 1)
  <root>/index.html    (a renderer over the same data)
"""
import glob
import html
import json
import os
import time

HOME = os.path.expanduser("~")
ROOT = os.environ.get("RENKU_DEV_REPO", HOME + "/renkuos-dev-repo") + "/root"
MANIFESTS = ROOT + "/status/manifests"
REPO = ROOT + "/arm64"


def load_manifests():
    builds = []
    for path in glob.glob(MANIFESTS + "/**/manifest.json", recursive=True):
        try:
            with open(path) as f:
                builds.append(json.load(f))
        except (OSError, ValueError):
            continue
    builds.sort(key=lambda b: b.get("ended") or "", reverse=True)
    return builds


def repo_info():
    info = {}
    try:
        with open(REPO + "/repo.info") as f:
            for line in f:
                parts = line.strip().split(" ", 1)
                if len(parts) == 2 and parts[0] in ("name", "baseurl", "identifier"):
                    info[parts[0]] = parts[1].strip().strip('"')
    except OSError:
        pass
    try:
        with open(REPO + "/repo.sha256") as f:
            info["sha256"] = f.read().strip()
    except OSError:
        pass
    info["packages"] = len(glob.glob(REPO + "/packages/*.hpkg"))
    return info


def render_html(status):
    rows = []
    for b in status["builds"]:
        hpkgs = ", ".join("%s (%s)" % (n, v["sha256"][:12])
                          for n, v in sorted(b.get("hpkgs", {}).items()))
        markers = "%d/%d" % (sum(1 for m in b.get("markers", []) if m.get("ok")),
                             len(b.get("markers", [])))
        rows.append(
            "<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td>"
            "<td>%s</td><td>%s</td><td>%s</td></tr>" % (
                html.escape(b.get("build_id", "?")),
                html.escape(b.get("result", "?")),
                html.escape(markers),
                html.escape("yes" if b.get("resumed") else "no"),
                html.escape(b.get("ended") or ""),
                html.escape(hpkgs),
                html.escape(b.get("log") or "")))
    repo = status["repo"]
    return """<!doctype html>
<meta charset="utf-8">
<title>RenkuOS dev builds</title>
<style>
 body { font: 15px system-ui, sans-serif; margin: 2rem; color: #222; }
 h1 { font-size: 1.3rem; } table { border-collapse: collapse; }
 th, td { text-align: left; padding: .35rem .7rem; border-bottom: 1px solid #ddd; }
 code { font-size: .85rem; } .muted { color: #666; }
</style>
<h1>RenkuOS dev builds</h1>
<p class="muted">generated %s &middot; schema %s &middot;
dev repository <code>%s</code> (%s packages, <code>%s</code>)</p>
<table>
<tr><th>build</th><th>result</th><th>markers</th><th>resumed</th>
<th>ended (UTC)</th><th>hpkgs</th><th>log</th></tr>
%s
</table>
<p class="muted">Machine-readable: <a href="status.json">status.json</a></p>
""" % (html.escape(status["generated_at"]), status["schema_version"],
       html.escape(repo.get("baseurl", "?")), repo.get("packages", 0),
       html.escape(repo.get("sha256", "?")[:16]), "".join(rows))


def main():
    status = {
        "schema_version": 1,
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "project": "RenkuOS",
        "repo": repo_info(),
        "builds": load_manifests(),
        "images": [],
    }
    with open(ROOT + "/status.json", "w") as f:
        json.dump(status, f, indent=2, sort_keys=True)
    with open(ROOT + "/index.html", "w") as f:
        f.write(render_html(status))
    print("status: %d build(s), repo %d packages" %
          (len(status["builds"]), status["repo"].get("packages", 0)))


if __name__ == "__main__":
    main()
