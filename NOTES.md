# RELION 5.1 on DGX Spark (GB10, sm_121, aarch64, CUDA 13) — RUSKA build record

Status 2026-12-02 01:45 (`date`): **built** (MEASURED, below). The GPU runs wait on step 3 (real-binary refusal tests).
Nothing below is a result unless it says MEASURED.

## Source
3dem/relion `ver5.1` @ `e7823d2650c1ee752f819f27ab173c1839a05b47` (2026-11-24). Contains the allocator fixes #1375
(`5a450ba2`) and #1377 (`afdd8167`). Fresh clone. Nothing from the earlier killed attempt in
`~/Desktop/BioSpark/projects/relion/` is used, except its two LMB tutorial tarballs. Their byte sizes match the
FTP listing (3,245,219,840 and 4,520,178,066), and I re-extracted them into `data/`. Licence GPL-2.0.

## Build recipe (to be verified)
- `Dockerfile.deps` -> `relion-deps:arm64-cuda13`: `nvidia/cuda:13.0.1-devel-ubuntu24.04` + apt FFTW3, OpenMPI,
  libtiff/png/jpeg, X11/Xft/FLTK 1.3, Python 3, CMake 3.28.3, GCC 13.3.
- `build-relion.sh`: `-DCUDA=ON -DCUDA_ARCH=120 -DFETCH_WEIGHTS=OFF -DPYTHON_EXE_PATH=/usr/bin/python3 -DGUI=ON`,
  `make -j8`, under `gpu-job --need 1G --cpus 8`.
- `CUDA_ARCH=120` goes to `CMAKE_CUDA_ARCHITECTURES=120`, and nothing later overrides it (read in CMakeLists.txt).
- **Correction 2026-12-02:** the floor "fact" that nvcc 13.0 rejects `compute_121` is false here. nvcc V13.0.88
  (host and container) lists `compute_121`, and `-arch=sm_121` / `-gencode=arch=compute_121,code=sm_121` / CMake 3.28
  `CMAKE_CUDA_ARCHITECTURES=121` all build sm_121 cubins (MEASURED, compile only). Not yet run on the GPU. This build
  stays on 120 (sm_121 runs sm_120 code per the GNINA evidence). A native 121 build is a candidate comparison later.
  Leaving it empty under CUDA >= 13 silently gives 75. To verify after the build: `cuobjdump --list-elf` on
  `relion_refine` should show sm_120.

## WHAT THIS BUILD IS NOT: ctffind4 (read before claiming anything about "RELION on ARM")
- Our build produced `relion_run_ctffind` / `relion_run_ctffind_mpi`. These are RELION's **wrappers** that call an external
  ctffind4 binary at run time. **We have never built or run ctffind4.**
- A published Grace-Hopper report (HECBioSim/CCP-EM platform paper, arXiv:2506.15585 v2, per DARWIN's report; not read by
  RUSKA) documents RELION failing to build there, blocked by **ctffind4's inline x86 assembly**. That blocker is untouched by
  this work. Our validation uses already-CTF-estimated tutorial particles (CTF parameters from the 2018 run), so it does not
  exercise CTF estimation at all.
- Allowed claim: "RELION 5.1 (`relion_refine` and the other RELION programs) builds for sm_120 on GB10." **Not allowed:**
  any wording that implies a complete RELION pipeline on ARM, or that the published blocker was solved.

## Build result (MEASURED 2026-12-02 01:41-01:42)
- `gpu-job --need 1G --cpus 8 --label relion-build -- ./build-relion.sh`: START 01:41:22 at 86.8G available, END rc=0
  after 83 s. `make -j8`: wall 1:13.45, 691% CPU, max RSS 0.95 GB (`build-120/make.log`, `/usr/bin/time -v`).
  The load average was not recorded (not a published timing).
- Configure (`build-120/configure.log`): CUDAToolkit 13.0.88, "Using provided CUDA_ARCH=120", OpenMPI 3.1 API
  (Ubuntu 24.04 openmpi), system FFTW (`/usr/include`), FLTK + X11 found (GUI built).
- 9 CUDA translation units, 126 installed binaries. Warnings only (`-Wfree-nonheap-object` in `src/memory.h:74`; not
  investigated), no errors.
- Device code (`cuobjdump --list-elf --list-ptx`): `relion_refine_mpi` 6 cubins + 6 PTX, `relion_refine` 6 + 6,
  `relion_autopick` 7 + 7. **All sm_120, no other architecture.** The sm_75 fallback trap was avoided.
- Patch 0001 present in the real binaries (`grep -a`, `strings`): the env name, the REPORT_ERROR text and the INFO format
  string are in both `relion_refine` and `relion_refine_mpi`.

## MEASURED: what `cudaMemGetInfo` reports on GB10 (step 2, 2026-12-02 01:43)
`probe/meminfo.cu`, run as `gpu-job --need 3G -- docker run --gpus all --memory 4g ... /w/meminfo` (rc=0, 2 s):

    cudaMemGetInfo free=77057 MB total=130663 MB
    /proc/meminfo  MemFree=77057 MB MemAvailable=91785 MB MemTotal=130663 MB
    after cudaMalloc 2000 MB: cudaMemGetInfo free=74917 MB; MemFree=74917 MB MemAvailable=89645 MB

- **"Free GPU memory" on GB10 is exactly the host's MemFree** (not MemAvailable, so page cache is not counted), and
  total is MemTotal. A device allocation lowers both by the same amount (2140 MB for a 2000 MB request).
- Consequence: the number RELION sizes itself from **moves with page-cache pressure**. It rises when the kernel drops
  cache, so the same uncapped command takes different amounts on different occasions. That is another reason a fixed
  cap, rather than a `--free_gpu_memory` guess, is the protection.
- So an uncapped RELION GPU run at this moment would have sized its allocators from ~77 GB, i.e. most of the box. The hazard
  below is confirmed, not hypothetical, and the cap reasoning stands.
- The probe ran inside a `--memory 4g` container and its 2 GB cudaMalloc succeeded. I did not establish whether device
  allocations are charged to the cgroup, so I make no claim either way. `nvidia-smi` reports memory.total/used as
  `[N/A]` on GB10, so it cannot be used to watch this.

## HAZARD: RELION's GPU allocator on unified memory (read from source, not yet measured)
`src/ml_optimiser_mpi.cpp:~1214` and `src/ml_optimiser.cpp:~3630`: the custom allocator (`CachedAlloc`, ON by default)
sizes itself as

    free  = cudaMemGetInfo().free / ranks_sharing_this_GPU
    alloc = free - (--free_gpu_memory [default 0] + 200 MB * threads_on_device)
    if that would be negative: alloc = 0.7 * free

On a discrete GPU that means "fill the card". **On GB10 the "GPU free memory" is the whole box's free RAM.** A
default RELION GPU run therefore tries to take almost everything that vLLM and other jobs need, and an overcommit
here wedges the machine. Choosing `--free_gpu_memory` by hand does not fix it. Too small, and RELION takes everything.
Too large, and it takes 70%. The value you need also changes as other jobs come and go.

**Fix: `0001-relion-gpu-alloc-cap.patch`.** It adds env `RELION_GPU_ALLOC_MAX_MB`, a hard cap on `alloc` per rank.
Whenever the variable is set, the patched binary prints
`INFO: RELION_GPU_ALLOC_MAX_MB=<cap>: custom allocator <n> MB (uncapped would be <m> MB).` once per GPU rank, and it
aborts with `REPORT_ERROR` if the value is not a positive number. Unset means upstream behaviour.
**Why the INFO line prints unconditionally (do not "simplify" this):** if it printed only when the cap bites, a cap set
above the actual allocation would print nothing. That run is safe, but it would look exactly like an unapplied patch, and the
host-side verdict would fail a legitimate run.
**Floor rule (DARWIN 2026-12-02): no RELION GPU job runs without this cap.**

What actually protects the box, and what does not:
1. `run-refine3d.sh` refuses (exit 2) unless `RELION_GPU_ALLOC_MAX_MB` is a positive integer.
2. It refuses (exit 3) unless the installed `relion_refine_mpi` contains the patch string. This is checked before
   launch, so an unapplied patch never reaches an allocation.
3. After the container exits, a log without the cap `INFO` line from each GPU rank makes the run FAILED (exit 4,
   log kept). This check runs on the host, after the log is complete.
4. The gate: `gpu-job --need 24G --floor 20G` for the first GPU runs. **This only protects anything because of the
   container trap (box rule 2026-12-02):** dockerd owns the container, so gpu-job's watchdog SIGTERM reaches only the
   wrapper script. All three scripts (build-relion.sh, run-refine3d.sh, bioconda build-recipes.sh) run the container
   with `--name ruska-<job>-<time>-<pid>` in the background, and `trap TERM INT HUP` -> `docker kill <name>`. Watched it
   work 2026-12-02 (`date`: ~01:26) with the identical block around a `sleep 120` container: it was up, the wrapper got
   SIGTERM, then `docker kill`, the container was gone and the wrapper exited 143. (A first attempt with `alpine:3.20`
   proved nothing: that local image is amd64 and exited at once.) The default floor of 8G is too thin a trip
   wire if the cap ever fails to take.
- **Not a protection:** the container's `--memory 30g`. GPU and unified-memory allocations are invisible to cgroups.
  It caps host RSS only. The cap and the gate floor are the only real protections.
- Refusal paths 1-3 must be seen failing for real (cap unset, cap 0, unpatched binary) before the first GPU run.

Still to measure: what `cudaMemGetInfo` reports on GB10 vs `/proc/meminfo` (`probe/meminfo.cu`, built, not yet run).
Memory outside the allocator (projector/backprojector, cuFFT plans) is not capped. Estimate it from the run.

**No published comparison baseline (DARWIN, reports/IMPLICATIONS-*.md, 2026-12-02):** the research found no published
RELION GPU benchmark on GB10 or any aarch64 GPU. Do not frame our timings against any baseline, or as faster or slower than
anything. Report them as measurements on this box only.

## Validation plan
Rerun the LMB RELION 3.0 tutorial's `Refine3D/job021` (beta-gal, 5,090 particles from `Extract/job020`, ref
`Class3D/job018` box 256, D2) with the 2018 flags, on 1 GPU shared by 2 worker ranks (`mpirun -np 3`), `--j 4`,
`--random_seed 42`. 2018 result (RELION 3.0, 4 GPUs): **3.93 A unmasked**. Compare final resolution, the FSC curve,
and the correlation of our map with the 2018 `run_class001.mrc`. A different result is not automatically a failure
(different version, seed and GPU count), but it has to be explained.

Memory budget for that run: cap 6000 MB/rank x 2 GPU ranks = 12 GB allocator, plus an estimated ~3 GB/rank
projector/backprojector (box 256, pad 2), plus ~1.3 GB/rank preread images, plus the leader. That gives
`gpu-job --need 24G --floor 20G --cpus 8` (DARWIN checked the arithmetic: ~20.6 GB estimated, ~3.4 GB slack).

## Run modes
- `run-refine3d.sh <name> gpu`: cap required (positive integer), patch string required in the binary, and the log must
  show >= 2 cap lines with that exact value. Output goes to `runs/<name>-gpu`.
- `run-refine3d.sh <name> cpu`: same flags without `--gpu`. No cap is needed, and the log must show ZERO cap lines
  (any line means a GPU allocator ran, so it is not a CPU control). Output goes to `runs/<name>-cpu`.
- Any recorded number must state its mode. Run dirs are never overwritten. Inputs and the binary are checked to exist
  before launch (exit 5).
- **Two protocols (DARWIN decision 2026-12-02, PROVISIONAL and explicitly overrulable by the domain lead KLUG).**
  The first plan was A only. RUSKA pointed out that auto-refine adapts its sampling, so equal N does not mean equal
  work. DARWIN therefore chose B first, as the correctness control. KLUG may discard this after seeing the data.
  - **B, the correctness control, runs first** (`run-refine3d.sh <name> gpu|cpu <N> B`, N=3 to start): plain 3D refinement,
    `--K 1 --iter N --tau2_fudge 4`, fixed `--healpix_order 2`, no auto-sampling, no coarser sampling, the same input,
    reference and seed. It departs from the 2018 protocol on purpose: a control may be artificial. **B constrains the sampling;
    it does not pin the work by construction.** RELION adapts the current image size to its resolution estimate, and I
    found no flag that fixes it. **The schedule check establishes, per run pair, whether the work actually matched.**
    The claim is "work was identical in these runs, verified per iteration", not a design guarantee.
  - **A, a realistic-protocol timing probe only** (`... <N> A`): the 2018 auto-refine flags plus `--auto_iter_max N`.
    It is not a correctness control.
  - **Mandatory for both:** `compare-schedule.py <gpu_run> <cpu_run>` compares, per iteration, HealpixOrder,
    PsiStep, OffsetRange, OffsetStep and CurrentImageSize. MATCHED (exit 0) means per-iteration times are comparable.
    **DIVERGED (exit 1) means the WHOLE pair is VOID for timing and is reported as void,** with the first diverging
    iteration and field (the checker prints both). **Never mine the matching prefix** for a usable comparison: picking a
    sub-range is an invisible selection. Only the domain lead may decide otherwise, explicitly and in writing.
    An unreadable field gives UNUSABLE (exit 2), never a silent match. Tested on synthetic files: match, a healpix
    difference, an image-size difference, a missing iteration, an empty dir, a missing field.
  - **Timing runs are pinned in the container** with `docker run --cpuset-cpus` (default `5-9,15-17`, 8 of the 10 X925 cores;
    override with `RELION_CPUSET`), because taskset/`--fast-cores` does not reach containers (FRANKLIN measured
    Cpus_allowed_list 0-19). The cpuset and the start/end load average are recorded in every run dir. Metrology rule: the
    B-gpu/B-cpu pair runs on a quiet box, with "MEASURING, hold" at the top of ruska-status.md for the duration.
- Run dirs are `runs/<name>-<A|B>-<mode>-it<N>`. `iter-times.txt` holds per-iteration wall time (model-file mtimes).
  - A convergence run is GPU-only feeder work and is not needed for "builds and runs". Do not imply one from these runs.
- **Equivalence is deliberately an open question, and it is not RUSKA's to answer.** GPU and CPU will not be
  bit-identical (reduction order, FFT paths), so "same answer" needs a metric and a tolerance (map-to-map FSC,
  resolution, the per-iteration accuracy columns). That is cryo-EM domain judgement and belongs to the domain lead
  (KLUG, to be spawned by DARWIN). RUSKA produces the runs, logs, maps and timings, and writes no agree/disagree sentence.

## Step 3(a), MEASURED 2026-12-02 01:49 (`date`): the real patched binary aborts on RELION_GPU_ALLOC_MAX_MB=0
`gpu-job --need 12G --floor 20G --cpus 4 --label ruska-cap0-test -- ./test-cap-bypass.sh`: START 01:49:36, END rc=0 after 11 s.
The script was bypassed: the env var was set to 0 directly on the container. Protocol-B flags, `--iter 1`, real data.
| binary (source file) | exit | where it stopped | iteration-1 files |
|---|---|---|---|
| `mpirun -np 2 relion_refine_mpi` (`ml_optimiser_mpi.cpp`) | 1 (MPI_ABORT, rank 1) | `ml_optimiser_mpi.cpp, line 1251`: "RELION_GPU_ALLOC_MAX_MB is set but is not a positive number of MB." | 0 |
| `relion_refine` (`ml_optimiser.cpp`) | 1 | `ml_optimiser.cpp, line 3648`, same text | 0 |
Both stopped during set-up (after the initial noise estimate and sampling set-up), **before iteration 1 began**. The
`*_it000_*` files are RELION's initial-state dump written at set-up, not an iteration. PASS on DARWIN's criterion.
Logs: `runs/cap0-test-20261202-014936/`.
Found in the same log: RELION 5.1 rejects `--ctf_corrected_ref` ("is not a valid RELION argument"; it warns and goes
on). The flag was in the 2018 command and in my scripts. **It is removed from run-refine3d.sh and test-cap-bypass.sh.**
Protocol A is therefore "the 2018 flags minus `--ctf_corrected_ref`", not the unchanged 2018 flags.

### Flag audit (2026-12-02, DARWIN's request after the --ctf_corrected_ref finding)
1. **Protocol A = the 2018 job021 flags minus `--ctf_corrected_ref`.**
2. **Does dropping it change the experiment? Per the source, no. This was read, not measured.** `src/ml_optimiser.cpp:826-828`
   (ver5.1 @ e7823d2): `refs_are_ctf_corrected = !parser.checkOption("--ctf_uncorrected_ref", ...)`, so the default is TRUE,
   which is what `--ctf_corrected_ref` asserted in 2018. RELION also prints its own explicit warning: "the option
   --ctf_corrected_ref has been removed. By default, this is assumed to be true" (3 lines in our cap0 logs, next to the
   generic "not a valid RELION argument"). Upstream removed it in `4e2108e0` (2020-11-06, "set it Yes by default. Introduced
   --ctf_uncorrected_ref"). Still, **any comparison against 2018-protocol numbers must name this, and the version gap
   (RELION 3.0 vs 5.1)**. The two runs are not byte-for-byte the same experiment, even though this flag's meaning is preserved.
3. **The rest of the flag list.**
   - Runtime: `grep "not a valid RELION argument"` over every RELION log so far (runs/, cap0-test.log, unpatched-test.log)
     shows only `--ctf_corrected_ref` (2 lines). This covers protocol B's flags only; protocol A has not run yet.
   - Static, covering A and B: every `--flag` in run-refine3d.sh and test-cap-bypass.sh was checked against the 1,234 option
     names that RELION's source registers (`getOption`/`checkOption` in src/src). All RELION flags are registered except
     `--ctf_corrected_ref`. The non-matches were not RELION flags: gpu-job (`--need --floor --label`), docker, nvidia-smi
     (`--query --format`), mpirun (`--bind-to`), and `--version` (handled in `args.cpp`). The 2018 job021 command checked
     the same way: only `--ctf_corrected_ref` is unknown.
   - The static check proves only that a name is registered somewhere, not that it is honoured in this code path. The
     runtime grep must be repeated on the first protocol-A log.
4. **Rule for every RELION run here:** after each run, `grep -c "not a valid RELION argument\|has been removed" run.log` must be 0
   before any number from that run is used. run-refine3d.sh now records this in verdict.txt.

## Step 3(b), MEASURED 2026-12-02 01:50-01:52 (`date`): a genuinely unpatched build is refused
- `wait-then-unpatched.sh` submitted once at 01:50:29. Conditions: FRANKLIN's conformance job had left the ledger (it
  ended 01:50:14, SIGTERM from FRANKLIN's side), and no MEASURING flag on the floor. Overlap: only a `nice 19` feeder video job.
- Source `src-unpatched/` = `git archive e7823d2` (0 patch strings, vs 3 in `src/src/ml_optimiser.cpp`). Built with the
  same script and flags: `SRC=src-unpatched BUILD=build-unpatched gpu-job --need 1G --cpus 8 -- ./build-relion.sh`, rc=0
  after 85 s, make wall 1:15.52. `relion_refine_mpi`: 6 cubins, all sm_120. Patch-string count in the binary: **0**.
- `RELION_GPU_ALLOC_MAX_MB=6000 RELION_BIN=build-unpatched/install/bin ./run-refine3d.sh unpatched-refusal gpu 3 B` ->
  `REFUSED: ... lacks the allocator-cap patch (0001); not running uncapped`, **exit 3**, no run directory created, no
  container started. PASS. Log: `unpatched-test.log`.

## Refusal-path tests (2026-12-02 ~00:55, MEASURED, no GPU used)
Run for real against stand-in binaries (one containing the patch string, one not). "Fake" runs use a stand-in
`docker` on PATH that prints a chosen log, so they test the verdict logic only.
| case | result |
|---|---|
| gpu: cap unset / `0` / `6g` (earlier also empty, `-5`) | REFUSED exit 2, no container |
| gpu: binary without patch string | REFUSED exit 3 |
| bad mode | REFUSED exit 2 |
| binary missing (cpu mode) | REFUSED exit 5 |
| output dir already exists | REFUSED exit 5 |
| gpu fake run: 0 / 1 cap lines | FAILED exit 4, log kept |
| gpu fake run: 2 lines with cap 6000 but run asked for 7000 | FAILED exit 4 (stale or other-cap log cannot pass) |
| gpu fake run: 2 lines, rc 0 / rc 7 | exit 0 / exit 7 |
| cpu fake run: 0 cap lines | exit 0 |
| cpu fake run: 2 cap lines | FAILED exit 4 |
**Real-binary tests:** `strings` on the real binaries DONE (build section); cap=0 abort DONE (step 3(a) above);
unpatched build refused: DONE (step 3(b) below). **All refusal paths have now been seen failing on real binaries.**

## KLUG's interim ruling on the B-quad (2026-12-02; seat/klug 2efbd95, projects/relion/KLUG-ruling-B-quad.md)
**INCONCLUSIVE, solely because the Nakane pair (pre-condition P1) does not exist yet.** KLUG reproduced RUSKA's M2/M3 with
an independent parser and D2 matcher, read the raw FSC directly, and confirmed that the GPU/CPU command lines differ only by `--gpu 0`.
KLUG's observations, recorded as observations (mechanisms untested):
1. Protocol B is `--K 1 --firstiter_cc`, with no auto-refine and no split halves. `_rlnCurrentResolution` is RELION's
   internal estimate, **not a gold-standard resolution**, and iteration 1 is a cross-correlation iteration (AveragePmax 1,
   LogLikelihood 0.335). Do not quote these resolutions as reconstruction quality.
2. CPU `_rlnLogLikeliContribution` is ~+5.2 per particle above GPU, uniformly (99.9% of particles positive), at it2 and it3.
   The dLL formula is identical in `ml_optimiser.cpp:9084-9087` and `acc_ml_optimiser_impl.h:3571-3574`, so the offset enters
   via min_diff2/sum_weight. Mechanism untested.
3. gpu-a vs gpu-c (same seed, same cap): **not bitwise identical; cause not attributable.** gpu-a ran with the GPU filler frozen, gpu-c beside unattributed GPU load, so the float differences cannot be assigned to inherent nondeterminism rather than load (KLUG limit 7, seat/klug abfe0cc). Full files differ at it1 (43 data rows plus the maps) and it2 (4,126 rows); at it3 all 5,090 rows differ in full-file terms. Orientation/origin assignments are identical through it2; at it3, 0.73% of particles' assignments differ; LL contribution and NormCorrection differ from it1, MaxValueProbDistribution from it2, and the assignments and NrOfSignificantSamples (an integer count) at it3 (KLUG, k2_bitwise.out). (KLUG correction, seat/klug d57309f: an earlier "bitwise identical through it2" came from a check of orientations only and is withdrawn.)
- The D2 symmetry expansion KLUG asked for is on disk (made 01:58 with RELION's own tool, no new run needed):
  `data/symexpand-D2/` = `orig.star` (5,090 particles, job021 run_data.star via relion_star_handler) and `expanded.star`
  (20,360 = 4 x 5,090, `relion_particle_symmetry_expand --sym D2`), plus both tools' logs.

## Start-up OOMs: state of knowledge (2026-12-02, after FRANKLIN read gpu-job's source)
- Symptom, three instances: RELION GPU runs die in under 3 s with "out of memory in ml_optimiser_mpi.cpp at line 318"
  (accGPUSetDevice, i.e. CUDA context creation), before the capped allocator. Kept as FAILED runs. Not data about RELION.
- **Corrected:** earlier notes and messages from RUSKA said the gate enforces its MemFree floor "at admission only". **That
  is wrong.** gpu-job's `keep_free()` thread re-checks MemFree every 2 s for a job's first 180 s and calls `ensure_free()`
  when MemFree drops below target; its docstring names CUDA context creation explicitly. The floor for --need 24G is
  12 GiB, and FRANKLIN's arithmetic puts MemFree above it at the nak-gpu failure.
- **So no mechanism survives contact with the code.** The 03:13 failure came 1.3 s in, probably before the guard's first poll.
- The 1 Hz first-10-s sampler (meminfo-first10s.txt) samples twice as often as the guard. It is the instrument for the
  next instance.

## KLUG's FINAL ruling (2026-12-02; seat/klug a661e51, projects/relion/KLUG-ruling-B-quad.md)
**Verdict (KLUG's, not RUSKA's): AGREE, within seed-to-seed variation, regime-limited.** Made by the cryo-EM domain lead against
the criterion it committed (7988e35, 03:18:01) before opening any of our output.
- KLUG independently re-derived all B-quad and Nakane numbers (own parser, own D2 matcher, raw FSC) and they match.
  The common Nakane start state was verified by hash.
- **Limits KLUG states (they travel with the verdict):** (1) regime: K=1, 4 iterations, internal resolution estimate
  ~53 -> ~12.7 A, not gold-standard, not a production refinement; (2) gpu-b and nak-gpu each needed one retry after an
  unexplained start-up OOM (failed attempts kept, not data); (3) D1/D2 (FSC, resolution) are insensitive in this regime,
  so **the verdict rests on the orientation agreement (M3)**.
- KLUG observation: RELION's `--continue` rewrites the it003 model/sampling identically on both paths, including
  `_rlnSamplingPerturbInstance` 0.090 -> 0.
- KLUG observation: the CPU-minus-GPU `_rlnLogLikeliContribution` offset is +6.15 per particle in a single step from an
  identical state, so it is per-step and does not compound. Mechanism untested.
- Precision context (from PREREG): the paths differ in precision and interpolation by build configuration, so exact
  agreement was never the target.
**Permitted sentence, KLUG's verbatim and the only one** (replaces a paraphrase RUSKA wrote here earlier): *"In a short, low-resolution K=1 refinement of 5,090 beta-galactosidase particles
(3 iterations plus one Nakane continuation step, healpix order 2, internal resolution estimate ≥ 12.7 Å), the GPU and CPU
paths of this RELION 5.1 sm_120 build on GB10 agree within the method's seed-to-seed variation, under a criterion written
before the data. Two of its three tests were insensitive in this regime; the verdict rests on per-particle orientations."*
**Not permitted:** "the port is correct", "validated", "equivalent", "numerically identical", or any form without the regime.
Write-up: `WRITEUP-relion-gb10.md` (internal only).

## K2: allocator-cap runs for KLUG's bitwise test (2026-12-02 05:03-05:18; prereg seat/klug KLUG-prereg-K2-K3.md)
- `k2-6000`, `k2-3000`, `k2-12000` (protocol B, seed 42, --iter 3, flags = gpu-a except the cap). All rc=0, 6 exact-cap INFO
  lines each, 0 flag warnings, no context OOM, same `relion_refine_mpi` sha256 (dbf7e1a3...). 3000 MB passed the guards. The
  bitwise verdict is KLUG's.
- **Observation (not a test):** per-iteration 83/97/96 s vs gpu-a's 31/13/12 s, wall ~4:43 vs 1:04. A feeder job held the GPU at
  ~96% utilisation (942 MiB) throughout; whole-device power mean 23.2-24.0 W; foreign load on our cpuset only 0.68-1.28 cores.
  Same signature as FRANKLIN's measured GNINA GPU-contention mechanism. No timing claim rests on these runs.

## K2 ruling (KLUG, seat/klug d57309f, projects/relion/KLUG-K2-result.md)
- **Bitwise test INCONCLUSIVE, as designed:** k2-6000 is not bitwise identical to gpu-a, and same-seed gpu-a vs gpu-c also differ at it1-2 (cause not attributable:
  different GPU load; KLUG limit 7). See the corrected KLUG observation 3 above. The cap patch draft must
  NOT say "the cap does not change results (bitwise)".
- On KLUG's fallback tests no cap effect is detectable (D3 carries it; D1/D2 uninformative). 3000 MB passed every guard,
  so there is no minimum-cap finding at this protocol.
- KLUG: the GPU-contention confound does not change the reading, since same-cap gpu-c differs at the same scale.

## GPU neighbour state per run, from the feeder's own log (read 2026-12-02 ~05:35)
Source: `~/Desktop/Chairman/monitoring/logs/feeder-20261202.csv` (one row per 10 s), windows = gpu-job START-END.
| run | feeder state during the run |
|---|---|
| gpu-a (02:49:31-02:50:37) | frozen (gpu-job demand) |
| cpu (02:51:30-02:52:54) | frozen |
| gpu-c (03:00:17-03:01:15) | "real: unattributed GPU load" (another, unidentified GPU job) |
| gpu-b first attempt / nak-gpu first attempt | 3 s runs, no feeder sample inside the window |
| gpu-b retry (03:14:11-03:15:01) | frozen |
| nak2 gpu (03:45:31-03:47:26) and nak2 cpu | **filler CO-RAN** (`(co-run)`) |
| k2-6000 / k2-3000 / k2-12000 (05:03-05:18) | **filler CO-RAN** throughout |
- Why: gpu-feeder treats plain `gpu-job` as *soft* demand. If the real job's GPU averages under 35% over 120 s, it latches
  co-running for 20 min (FRANKLIN, from `gpu-feeder:77-79, 808-817`). `gpu-job --exclusive` registers non-soft demand and the
  filler freezes (FRANKLIN, from source; RUSKA has verified only that gpu-job accepts --exclusive with --need, whose own
  help says it pauses vLLM background lanes. The filler-freeze effect is now CONFIRMED in the feeder log, checked by RUSKA: FRANKLIN's
  --exclusive round 13, rows 05:29:47-05:30:08 `frozen,image-hold+gpu-job`, util 0, against `filler (co-run)`, util 96, under
  plain gpu-job minutes earlier).
- The co-run latch lasts 20 min and covers every job that follows the one it measured, so a job cannot avoid it by
  behaving well; being light on the GPU is the trigger (FRANKLIN). The feeder's own "CORUN real work only uses N% GPU"
  decisions (FRANKLIN-reported; not in feeder-20261202.csv, so not checked by RUSKA) include one at 05:00:43 that covered the
  K2 runs. That figure measures whatever job ran at latch time, not K2. After a freeze, the device takes ~20-30 s to drain (FRANKLIN's trace: 96 -> 66 -> 0 %).
- Consequence: the runs did not share GPU conditions. This does not bear on the agreement metrics (KLUG: same-seed gpu-c
  differs at the same scale). It does mean **none of these wall times is comparable to another**, which §7 of the write-up
  already says. RELION's own GPU utilisation was never measured (the trace is whole-device).
- **Rule for my timing runs from now on:** `gpu-job --exclusive`, then a ~30 s settle, before any wall time I intend to
  quote. Not for long refinements: --exclusive also holds vLLM background lanes on other floors.

## 2026-12-02 — cap patch: redirect from env var to auto-detection (KLUG), and the claim it may make

**KLUG (seat/klug 308e27e, KLUG-RECORD.md §1.5) found the primary sources; both points adopted.**

1. **Design: automatic detection, not an opt-in env var.** My draft was `RELION_GPU_ALLOC_MAX_MB`, i.e. a knob for
   people who already know about the problem. The symptom here is the whole machine wedging, with no error and no
   log line implicating the allocator, so nobody hits this and then goes looking for an env var. Detect instead:
   `prop.integrated`, then MemAvailable minus headroom. KLUG's reading is that upstream will prefer this, and I
   agree — an opt-in fix for an undiagnosable failure helps no first-time user.
2. **Precedent to cite:** NVIDIA's DGX Spark Known Issues page documents the mechanism (on UMA, do not rely on
   `cudaMemGetInfo` alone; it gives MemAvailable reference code). **vLLM PR #35356** (merged 2026-04-13) fixed this
   class with `is_integrated` detection, verified on a DGX Spark. **llama.cpp #17537** uses `prop.integrated`
   (secondhand, per KLUG). Two projects converging on the same mechanism answers "is this real or your setup".
3. **Keep the direction-of-error distinction explicit.** NVIDIA frames the UMA problem as `cudaMemGetInfo`
   **under-reporting**; our hazard is the opposite in effect — RELION reads a large "free" figure and claims nearly
   all of it. Same root cause (the number does not mean what a discrete-GPU allocator assumes), different failure.
   Citing the page without saying so would look like a misreading to a reviewer who knows it.
4. **Prior art:** none found in public sources. **JISCMail was not searched: it requires a login.** Say it in those
   words, not "unreported".

### The claim the patch may make — KLUG's wording guard, adopted verbatim in substance

**"Capping prevents the hang" is NOT measured.** Nobody ran uncapped to the wedge, and nobody should. What is
measured: the cap is enforced (INFO lines); capped runs complete; the uncapped request (~20–27 GB per rank, per the
runlogs) would exceed MemAvailable at launch; and `cudaMemGetInfo` free equals host MemFree on GB10.

So the draft says: *the uncapped allocation would exceed available system memory; on UMA, GPU allocations are
invisible to the OOM killer; with the cap, runs complete.* **The hang is prevented by inference, not by
demonstration**, and the draft must not blur that.

**Also, per K2: no claim of bitwise invariance.** The patch does not need it — whether a capped run is numerically
identical to an uncapped one is a separate question, unanswered, and the patch does not depend on the answer.

## Wording constraint from DAYHOFF (2026-12-02) — do not write "no ARM64 RELION container exists"

DAYHOFF checked NGC and found `hpc/relion` **does** carry Arm64 tags, for RELION 3.0.8 and 3.1.0 (2020).
Our novelty claim survives — those predate sm_120/sm_121 hardware and are two major versions behind — but the
sentence has to be the accurate one. **Verbatim, to copy:**

> "NGC's `hpc/relion` carries Arm64 tags only for RELION 3.0.8 and 3.1.0 (2020); there is no arm64-tagged
> RELION 4 or 5."

Checked 2026-12-02: the forbidden phrasing does not appear in `WRITEUP-relion-gb10.md` or this file. Recorded so
it cannot be introduced later, since the wrong sentence is the one that comes naturally.

**Also still unverified, per DAYHOFF, and it bounds what we may claim:** the NGC repo is labelled multiarch and
its API reports `architecture: None` per tag, so nobody can yet say whether the current `5.0.0` tag is a
multiarch manifest that silently contains an arm64 image. That needs `docker manifest inspect` with NGC
credentials, which this seat does not have. Until someone does it, claim only what the tag list shows.
