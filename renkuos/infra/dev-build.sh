#!/bin/bash
# dev-build.sh <port> [--resume]
#
# Deterministic-ish haikuporter wrapper for the build VM:
#   - wipes the port's work dir unless --resume is given (a stale work dir can
#     make haikuporter skip the whole patch set and produce a binary that does
#     not contain the patches);
#   - unpacks and patches first, checks per-port source markers, and only then
#     builds;
#   - stores the hpkgs in a content-addressed artifact dir with a manifest of
#     inputs, environment and outputs (schema shared with status.json).
#
# Haiku environment: needs LIBRARY_PATH=/boot/system/lib (runtime_loader uses
# LIBRARY_PATH as the complete search path).
#
# Host-specific paths come from the environment so the same script runs on the
# VM and on a second builder (the Pi 5 KVM guest):
#   RENKU_TREE, RENKU_ARTIFACTS, RENKU_LOGDIR, RENKU_JOBS, RENKU_GET_DEPS=1
set -u
set -o pipefail

PORT=${1:-}
RESUME=${2:-}
[ -n "$PORT" ] || { echo "usage: $0 <port> [--resume]" >&2; exit 2; }

TREE=${RENKU_TREE:-/boot/home/haikuports}
ART=${RENKU_ARTIFACTS:-/boot/home/dev-artifacts}
LOGDIR=${RENKU_LOGDIR:-/boot/home}
JOBS=${RENKU_JOBS:-12}
GET_DEPS=${RENKU_GET_DEPS:-}
export LIBRARY_PATH=/boot/system/lib

cd "$TREE" || exit 1
# Resolve the recipe by name first: the port directory often does not match the
# port (llvm23 lives in sys-devel/llvm, mesa in sys-libs/mesa). haikuporter -o
# only reports port directories, so it is the fallback for ports whose recipes
# are not prefixed with the port name.
RECIPE=$(find . -maxdepth 3 -name "$PORT-*.recipe" 2>/dev/null | sort -V | tail -1)
if [ -z "$RECIPE" ]; then
	PORTDIR=$(haikuporter -o "$PORT" 2>/dev/null | awk -v p="$PORT" -F/ '$NF == p {print; exit}')
	[ -n "$PORTDIR" ] || { echo "error: no port dir for '$PORT'" >&2; exit 1; }
	RECIPE=$(ls "$PORTDIR"/*.recipe 2>/dev/null | sort -V | tail -1)
fi
[ -f "$RECIPE" ] || { echo "error: no recipe for '$PORT'" >&2; exit 1; }
PORTDIR=$(dirname "$RECIPE")
BASE=$(basename "$RECIPE" .recipe)
VER=${BASE##*-}
REV=$(sed -n 's/^REVISION="\(.*\)"$/\1/p' "$RECIPE" | head -1)
REV=${REV:-1}
PKGNAME=${BASE%-*}
WORK=$PORTDIR/work-$VER

if [ "$RESUME" = "--resume" ]; then
	echo "resuming work dir $WORK"
else
	echo "cleaning work dir $WORK"
	rm -rf "$WORK"
fi

STAMP=$(date -u +%Y%m%d-%H%M%S)
START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
LOG=$LOGDIR/build-$PORT-$STAMP.log
INFRA_SHA=$(sha256sum "$0" | cut -d' ' -f1)
FREE_MIB=$(df -b /boot | awk '$1 == "/boot" || $7 == "/boot" {print int($2/1048576); exit}')
echo "log: $LOG"

# 1. download, unpack, patch only; fail here in minutes, not hours.
python3.14 -u /boot/system/bin/haikuporter -y -G ${GET_DEPS:+--get-dependencies} -b "$PORT" 2>&1 | tee "$LOG" || {
	echo "error: unpack/patch failed"; tail -20 "$LOG"; exit 1; }

# 2. source markers: prove the patches that matter actually landed.
MARKERS=""
marker() {
	if grep -q "$2" "$1"; then
		MARKERS="$MARKERS$1|$2|ok
"
	else
		echo "error: marker '$2' missing in $1 (patch not applied?)" >&2
		exit 1
	fi
}
case "$PORT" in
	mesa)
		S=$WORK/sources/mesa-$VER
		marker "$S/src/egl/drivers/haiku/egl_haiku.cpp" "RENKU_EGL_SW"
		marker "$S/src/egl/drivers/haiku/egl_haiku.cpp" "/dev/gpu/mali"
		marker "$S/src/egl/drivers/haiku/egl_haiku.cpp" ".width = (int)width"
		marker "$S/src/panfrost/lib/kmod/haiku_kmod.c" "MALI_IOCTL"
		;;
	llvm21|llvm22|llvm23)
		S=$WORK/sources/llvm-project-$VER.src
		marker "$S/clang/lib/Driver/ToolChains/Gnu.cpp" "aarch64-unknown-haiku"
		marker "$S/openmp/runtime/src/kmp_os.h" "KMP_OS_WASI || KMP_OS_HAIKU"
		;;
esac

# 3. build.
python3.14 -u /boot/system/bin/haikuporter -y -j"$JOBS" -G "$PORT" 2>&1 | tee -a "$LOG" || {
	echo "error: build failed"; tail -30 "$LOG"; exit 1; }

END=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# 4. collect artifacts and write the manifest.
OUT=$ART/$PORT/$VER-$REV
mkdir -p "$OUT"
rm -f "$OUT"/*.hpkg
for f in "$TREE"/packages/$PKGNAME*-$VER-$REV-*.hpkg; do
	[ -f "$f" ] && cp -f "$f" "$OUT/"
done
MARKERS="$MARKERS" FREE_MIB=${FREE_MIB:-0} JOBS=$JOBS START=$START END=$END \
INFRA_SHA=$INFRA_SHA RESUME=$RESUME \
python3.14 - "$PORT" "$VER" "$REV" "$RECIPE" "$LOG" "$OUT" <<'PY'
import hashlib, json, os, platform, sys, time
port, ver_, rev, recipe, log, out = sys.argv[1:7]
def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()
patchset = recipe.replace('.recipe', '.patchset')
patches = os.path.join(os.path.dirname(recipe), 'patches', os.path.basename(patchset))
markers = []
for line in os.environ.get('MARKERS', '').splitlines():
    if line.count('|') == 2:
        f_, m_, ok = line.split('|')
        markers.append({'file': f_, 'marker': m_, 'ok': ok == 'ok'})
try:
    free = int(os.environ.get('FREE_MIB', '0'))
except ValueError:
    free = 0
entry = {
    'schema_version': 1,
    'build_id': '%s-%s-%s' % (port, ver_, rev),
    'port': port, 'version': ver_, 'revision': rev,
    'branch': None, 'commit': None,
    'inputs': {
        'recipe_sha256': sha(recipe),
        'patchset_sha256': sha(patches) if os.path.exists(patches) else None,
        'source_uri': None,
    },
    'markers': markers,
    'environment': {
        'machine': platform.uname().machine + '/' + platform.uname().system,
        'jobs': int(os.environ.get('JOBS', '0')),
        'library_path': os.environ.get('LIBRARY_PATH'),
        'free_space_mib': free,
        'clock_set': True,
    },
    'resumed': os.environ.get('RESUME') == '--resume',
    'infra_sha256': os.environ.get('INFRA_SHA'),
    'started': os.environ.get('START'),
    'ended': os.environ.get('END'),
    'result': 'success',
    'log': log,
    'hpkgs': {},
    'signature': None,
    'published': False,
}
for name in sorted(os.listdir(out)):
    if name.endswith('.hpkg'):
        entry['hpkgs'][name] = {'sha256': sha(os.path.join(out, name)),
                                'size': os.path.getsize(os.path.join(out, name))}
with open(os.path.join(out, 'manifest.json'), 'w') as f:
    json.dump(entry, f, indent=2, sort_keys=True)
print('manifest:', os.path.join(out, 'manifest.json'))
PY
echo "artifacts: $OUT"
