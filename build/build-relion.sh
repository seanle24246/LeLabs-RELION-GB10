#!/usr/bin/env bash
# Build RELION (ver5.1) inside relion-deps:arm64-cuda13 for sm_120 (runs on GB10 sm_121).
# Source is mounted read-only; build tree and install prefix live on the host in ./build-120.
# Launch from the host:  gpu-job --need 1G --cpus 8 --label relion-build -- ./build-relion.sh
set -euo pipefail
# The gate tool is located via PASSWD, not $HOME. RUSKA 2026-12-02: with the path taken from $HOME, a caller
# could point this script at its own floor-holds that exits 0 and run the payload with a hold up (demonstrated,
# not theorised). floor-holds derives its STATE dir from passwd (DARWIN 5dcbea5); this closes the matching hole
# in how the tool is FOUND. Both must be unsettable, or the hole just moves again. There is deliberately NO
# env override for this path: an overridable gate "for testability" is the same bypass wearing another name.
FH="$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f6)/Desktop/BioSpark/bin/floor-holds"
[ -x "$FH" ] || { echo "guard: floor-holds not found at $FH" >&2; exit 75; }
"$FH" || exit 75   # metrology hold check, mechanical (DARWIN 8e068ee)
HERE="$(cd "$(dirname "$0")" && pwd)"
JOBS="${JOBS:-8}"
BUILD="${BUILD:-build-120}"
SRC="${SRC:-src}"   # e.g. SRC=src-unpatched BUILD=build-unpatched for the refusal test
mkdir -p "$HERE/$BUILD"
# Box rule (2026-12-02): dockerd owns the container, so gpu-job's SIGTERM (watchdog/eviction) never reaches it.
# Run it named and in the background, and kill it by name if we are signalled.
CNAME="ruska-relion-build-$(date +%s)-$$"
trap 'echo "signal: docker kill $CNAME" >&2; docker kill "$CNAME" >/dev/null 2>&1; exit 143' TERM INT HUP
docker run --rm --name "$CNAME" --memory 40g --memory-swap 40g --cpus "$JOBS" \
  --user "$(id -u):$(id -g)" -e HOME=/tmp \
  -v "$HERE/$SRC:/src:ro" -v "$HERE/$BUILD:/build" -w /build \
  relion-deps:arm64-cuda13 bash -c "
    set -euo pipefail
    cmake /src -DCMAKE_BUILD_TYPE=Release \
      -DCUDA=ON -DCUDA_ARCH=120 \
      -DCMAKE_CUDA_COMPILER=/usr/local/cuda/bin/nvcc \
      -DFETCH_WEIGHTS=OFF -DPYTHON_EXE_PATH=/usr/bin/python3 \
      -DFORCE_OWN_FFTW=OFF -DGUI=ON \
      -DCMAKE_INSTALL_PREFIX=/build/install 2>&1 | tee configure.log
    # RC-BEARING PIPE FIX (DARWIN, unconditional rule 2026-12-02). make piped into tee, and
    # make install piped into tail, both discarded make's exit code: a FAILED BUILD reported
    # success and the broken tree would then be used. Capture first, show second, act on the rc.
    # NOTE ON QUOTING: this whole block lives inside docker ... bash -c "..." (line 18), so it
    # must contain NO double quotes and NO backticks. My first attempt used both; the quotes
    # closed the outer string and gave a syntax error, and the backticks in the COMMIT MESSAGE
    # ran as command substitution and executed make in the repo root.
    /usr/bin/time -v make -j$JOBS > make.log 2>&1; rc=$?
    tail -40 make.log
    if [ $rc -ne 0 ]; then echo make FAILED rc=$rc, see make.log >&2; exit $rc; fi
    make install > make-install.log 2>&1; rc=$?
    tail -3 make-install.log
    if [ $rc -ne 0 ]; then echo make install FAILED rc=$rc >&2; exit $rc; fi
  " &
wait $!
