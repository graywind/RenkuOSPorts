#!/bin/bash
# Pull built hpkgs from the build VM and regenerate the local dev repository.
# Host settings come from the optional config file:
#   ~/.config/renku-infra.env (RENKU_DEV_REPO, RENKU_VM, RENKU_SSH_KEY,
#   RENKU_PACKAGE_REPO, RENKU_PACKAGE_REPO_LIBS, RENKU_REPO_URL)
set -e
cfg=${XDG_CONFIG_HOME:-$HOME/.config}/renku-infra.env
[ -f "$cfg" ] && . "$cfg"
BASE=${RENKU_DEV_REPO:-$HOME/renkuos-dev-repo}
ROOT=$BASE/root/arm64
VM=${RENKU_VM:-user@renku-build}
SSH=(ssh -o BatchMode=yes ${RENKU_SSH_KEY:+-i "$RENKU_SSH_KEY"})
TOOL=${RENKU_PACKAGE_REPO:?set RENKU_PACKAGE_REPO}
LIBS=${RENKU_PACKAGE_REPO_LIBS:-}
BASEURL=${RENKU_REPO_URL:-http://localhost:8099/arm64}
mkdir -p "$ROOT/packages"
TMP=$(mktemp -d)
"${SSH[@]}" "$VM" 'cd /boot/home/haikuports/packages && tar cf - *.hpkg' | tar xf - -C "$TMP"
# keep the newest revision of each package name
# sort -V so the highest version/revision of each name is copied last
for f in $(ls "$TMP"/*.hpkg | sort -V); do
	b=$(basename "$f")
	base=${b%-*-*-*.hpkg}
	for old in "$ROOT/packages/$base"-*-*-*.hpkg; do
		[ -e "$old" ] && rm -f "$old"
	done
	cp -f "$f" "$ROOT/packages/$b"
done
rm -rf "$TMP"
cat > "$ROOT/repo.info" <<INFO
name RenkuDev
vendor "Haiku Project"
summary "RenkuOS development builds for arm64 (local, untested)"
priority 2
baseurl $BASEURL
identifier tag:renkuos.org,2026:repositories/dev/arm64
architecture arm64
INFO
(cd "$ROOT" && env ${LIBS:+LD_LIBRARY_PATH=$LIBS} "$TOOL" create -q repo.info packages/*.hpkg)
(cd "$ROOT" && sha256sum repo | cut -d" " -f1 > repo.sha256)
echo "dev repo: $(ls "$ROOT/packages" | wc -l) packages"
# build manifests -> status surface (status.json + index.html)
mkdir -p "$BASE/root/status/manifests"
"${SSH[@]}" "$VM" 'cd /boot/home/dev-artifacts 2>/dev/null && tar cf - $(find . -name manifest.json)' 2>/dev/null | tar xf - -C "$BASE/root/status/manifests" 2>/dev/null || true
RENKU_DEV_REPO=$BASE python3 "$(dirname "$0")/dev-status.py"
