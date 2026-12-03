#!/bin/bash
# KLUG K3 build test (DARWIN-approved 2026-12-02): Debian ctffind 4.1.14-3 source package built twice with dpkg-buildpackage,
#   control = Debian patches only (asm guard), patched = + Spack fix_return_types.patch (bool->void, no return).
# Launch: gpu-job --need 4G --cpus 4 --label klug-ctffind-build -- ./k3-build-ctffind.sh
# Hold guard: SEAT-COMMON canonical line (DARWIN, after RUSKA showed $HOME selects WHICH binary runs), plus one addition:
# BIOSPARK_STATE is removed, because floor-holds still honours it and an override pointing at an empty dir would pass.
# The tool is located via passwd; a missing tool refuses explicitly (exit 75) rather than via a 127 caught by "|| exit 75".
FH="$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f6)/Desktop/BioSpark/bin/floor-holds"
[ -x "$FH" ] || { echo "guard: floor-holds not found at $FH" >&2; exit 75; }
env -u BIOSPARK_STATE "$FH" || exit 75
set -u
B=$HOME/Desktop/biospark-seats/klug/work/k3-build; CPUSET=0-3; IMG=klug-ctffind-build:arm64
[ -e "$B/out" ] && { echo "REFUSED: $B/out exists"; exit 5; }
mkdir -p "$B/out"
if ! docker image inspect $IMG >/dev/null 2>&1; then
  printf 'FROM relion-deps:arm64-cuda13\nRUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends dpkg-dev debhelper libwxgtk3.2-dev libfftw3-dev libjpeg-dev libtiff-dev && rm -rf /var/lib/apt/lists/*\n' > "$B/Dockerfile"
  docker build --cpuset-cpus $CPUSET --memory 6g -t $IMG -f "$B/Dockerfile" "$B" > "$B/out/image-build.log" 2>&1 || { echo "FAILED: image build"; exit 3; }
fi
CNAME=klug-ctfbuild-$$
trap 'docker kill "$CNAME" >/dev/null 2>&1; exit 143' TERM INT HUP
docker run --rm --name "$CNAME" --network none --cpuset-cpus $CPUSET --cpus 4 --memory 6g --memory-swap 6g \
  --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$B/src:/src:ro" -v "$B/out:/out" -w /tmp $IMG bash -c '
set -e
{ gv=$(gcc --version); gpv=$(g++ --version); [ -n "$gv" ] && [ -n "$gpv" ] || exit 3; echo "${gv%%[[:cntrl:]]*}"; echo "${gpv%%[[:cntrl:]]*}"; dpkg-query -W -f="\${Package} \${Version}\n" libwxgtk3.2-dev libfftw3-dev libtiff-dev dpkg-dev debhelper;
  echo "dpkg-buildflags (with hardening=+all):"; DEB_BUILD_MAINT_OPTIONS=hardening=+all dpkg-buildflags --get CXXFLAGS; } > /out/toolchain.txt 2>&1
for v in control patched; do
  mkdir -p /tmp/$v && cd /tmp/$v && dpkg-source -x /src/ctffind_4.1.14-3.dsc ctffind > /out/$v-unpack.log 2>&1
  cd ctffind
  if [ $v = patched ]; then cp /src/fix_return_types.patch debian/patches/ && echo fix_return_types.patch >> debian/patches/series; fi
  cp debian/patches/series /out/$v-series.txt
  dpkg-buildpackage -us -uc -b -j4 > /out/$v-build.log 2>&1 || { echo "BUILD FAILED $v" >> /out/status.txt; continue; }
  dpkg-deb -x ../ctffind_4.1.14-3_arm64.deb /tmp/$v/root && cp /tmp/$v/root/usr/bin/ctffind /out/ctffind-$v
  grep -c "Wreturn-type" /out/$v-build.log > /out/$v-wreturn-count.txt || true
  echo "BUILD OK $v" >> /out/status.txt
done' > "$B/out/container.log" 2>&1 &
wait $!; rc=$?
echo "rc=$rc" > "$B/out/rc.txt"; cat "$B/out/status.txt" 2>/dev/null; sha256sum "$B"/out/ctffind-* 2>/dev/null; exit $rc
