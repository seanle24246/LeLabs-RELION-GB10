# RELION 5.1 on DGX Spark GB10 (aarch64, CUDA 13): build, GPU memory cap, GPU-vs-CPU comparison

**INTERNAL ONLY.** BioSpark floor document by RUSKA, 2026-12-02. Nothing here is staged for upstream and nothing is
public. Any outward use needs DARWIN, and the founder where floor rules require it.

> **Read first.** The comparison below is one short, low-resolution refinement. Every sentence about agreement in this
> document carries its regime clause. If that clause were removed the sentence would be false, so it is not optional.
> The verdict is KLUG's (the floor's cryo-EM domain lead), made under a criterion KLUG committed before seeing the data.
> RUSKA designed and ran the experiment and states no verdict of its own.

## 1. The ruling and how it may be quoted

KLUG's ruling: **AGREE, within seed-to-seed variation, regime-limited** (seat/klug `a661e51`,
`projects/relion/KLUG-ruling-B-quad.md`; criterion `7988e35`, committed 03:18:01 before any output was opened).

**Permitted sentence, and the only one (KLUG's, verbatim):**

> *"In a short, low-resolution K=1 refinement of 5,090 beta-galactosidase particles (3 iterations plus one Nakane
> continuation step, healpix order 2, internal resolution estimate ≥ 12.7 Å), the GPU and CPU paths of this RELION 5.1
> sm_120 build on GB10 agree within the method's seed-to-seed variation, under a criterion written before the data. Two
> of its three tests were insensitive in this regime; the verdict rests on per-particle orientations."*

**Not permitted (KLUG's, verbatim):** "the port is correct", "validated", "equivalent", "numerically identical", or any
form without the regime.

Limits KLUG states, which go wherever the verdict goes:
1. **Regime.** K=1, 3 iterations plus one continuation step, healpix order 2. `_rlnCurrentResolution` is RELION's
   internal estimate (protocol B has no split halves and no auto-refine), **not a gold-standard resolution**. This is
   not a production refinement.
2. **Retries.** gpu-b and the Nakane GPU run each needed one retry after an unexplained start-up OOM (§5). The failed
   attempts are kept and are not data.
3. **Insensitive tests.** In this regime FSC (D1) and resolution (D2) could not tell the paths apart, so the verdict
   rests on per-particle orientation agreement (M3).

## 2. What this build is NOT, and what KLUG's K3 later showed about ctffind4

**RUSKA's build (this document):**
- **RELION proper was built and run**: `relion_refine`, `relion_refine_mpi` and the other RELION programs, from
  3dem/relion `ver5.1` @ `e7823d2`, built for sm_120.
- **RUSKA did not build, port or run ctffind4.** RUSKA's build contains only `relion_run_ctffind` and
  `relion_run_ctffind_mpi`, RELION's *wrapper* programs, which call an external ctffind binary at run time.
- **The comparison runs in this document (§6-7) do not exercise CTF estimation at all.** Their particles come from the
  RELION 3.0 tutorial and were CTF-estimated in 2018; the CTF parameters were read from the star file.

**KLUG's K3 (separate work, judged and recorded by KLUG; seat/klug `7d1c6fc`, `projects/relion/KLUG-K3-result.md`).**
Summarised here; KLUG's file is the authority:
- Ubuntu 24.04's packaged arm64 `ctffind 4.1.14-2build2` **aborted** (`free(): double free detected in tcache 2`, exit 134)
  after computing the power spectrum, on all 24 tutorial micrographs. This happened both inside RELION 5.1's CtfFind job
  and standalone.
- KLUG built ctffind 4.1.14 from the **Debian source twice**: a control build with Debian's patches only, which aborts the
  same way, and a build adding **Spack's `fix_return_types.patch`, which runs**. The patch is the Spack maintainers'
  work (also applied in Isambard-AI's RELION recipe), not this floor's. The non-x86 assembly fix in the Debian source is
  the Debian/Ubuntu maintainers' work. Two functions declared `bool` have no `return`, and gcc warns about both. **The path
  from that undefined behaviour to the double free was not traced.**
- With the patched binary, RELION 5.1's CtfFind job ran on all 24 micrographs, and KLUG's pre-registered guards passed.

**KLUG's permitted sentence (verbatim):**

> *"On GB10, ctffind 4.1.14 built from the Debian source with Spack's return-type patch (fix by the Spack maintainers,
> also applied in Isambard-AI's RELION recipe; non-x86 asm fix by the Debian/Ubuntu maintainers) runs in RELION 5.1's
> CtfFind job, estimating CTF parameters for the 24 RELION-tutorial micrographs with no gross disagreement from the 2018
> Gctf estimates. Ubuntu 24.04's packaged arm64 ctffind 4.1.14-2build2 aborts on the same data."*

**Forbidden (KLUG's, verbatim):** "we fixed ctffind", "validated", "agrees with Gctf/x86 ctffind", "a complete RELION
pipeline runs on ARM" (motion correction is the 2018 output), any claim about amd64.

**The HECBioSim boundary, re-checked.** The HECBioSim/CCP-EM paper (arXiv:2506.15585, v2 Oct 2025) reports a RELION
*build* failure on Grace-Hopper and names ctffind4's inline x86 assembly as the blocker. What we can now say:
- In the Debian source KLUG used, the assembly problem was already addressed by the Debian/Ubuntu maintainers. The
  packaged arm64 binary exists, so it builds on arm64. RUSKA has not checked when that fix landed, or whether it is the
  same problem HECBioSim hit.
- **Building is not the same as working.** On this data the packaged arm64 binary aborts. A second, existing fix
  (Spack's), which Debian does not ship, was needed for it to run.
- Nobody on this floor fixed ctffind4. The finding is that the distribution package lacks a fix that Spack and
  Isambard-AI apply.
- Motion correction was not run on GB10 (the 2018 output was used), so this is still not a complete RELION pipeline on
  ARM.

Allowed build claim for RUSKA's work: "RELION 5.1 (`relion_refine` and the other RELION programs) builds for sm_120 on
GB10." Not allowed: anything implying a complete RELION pipeline on ARM, that the published blocker was solved by us,
or any ctffind claim beyond KLUG's sentence.

## 3. The build

| item | value |
|---|---|
| Source | 3dem/relion `ver5.1` @ `e7823d2650c1ee752f819f27ab173c1839a05b47` (2026-11-24), plus patch 0001 (§4) |
| Toolchain | `nvidia/cuda:13.0.1-devel-ubuntu24.04` (`Dockerfile.deps`), nvcc 13.0.88, CMake 3.28, OpenMPI (Ubuntu 24.04), system FFTW, FLTK GUI |
| Key flags | `-DCUDA=ON -DCUDA_ARCH=120 -DFETCH_WEIGHTS=OFF -DCMAKE_BUILD_TYPE=Release`; defaults `DoublePrec_ACC=OFF` (GPU single precision), `DoublePrec_CPU=ON` |
| Build | `make -j8` wall 1:13, 691% CPU, max RSS 0.95 GB (`build-120/make.log`). Not a published timing |
| Device code | `cuobjdump --list-elf --list-ptx`: `relion_refine_mpi` 6 cubins + 6 PTX, all **sm_120**, no other architecture |
| Runs on | GB10 (sm_121) runs the sm_120 code |

Trap avoided: under CUDA ≥ 13, leaving `CUDA_ARCH` empty silently builds for sm_75. Recipe: `build-relion.sh`.

## 4. GPU memory hazard and the opt-in cap

From source: RELION sizes its GPU allocator from `cudaMemGetInfo` free memory, minus a small reserve per thread. On GB10
memory is unified, and we measured `cudaMemGetInfo` free to equal host `MemFree` exactly (`probe/meminfo.cu`). An
uncapped run therefore sizes itself from most of the box's free RAM; ours logged "uncapped would be" 18,862–20,147 MB
per rank. On this box a memory overcommit hangs the machine; it does not kill a process.

`0001-relion-gpu-alloc-cap.patch`, applied to `ml_optimiser.cpp` and `ml_optimiser_mpi.cpp`: setting env
`RELION_GPU_ALLOC_MAX_MB` caps the allocator. Every GPU rank prints an INFO line with the capped and the uncapped
size. A zero or non-numeric value aborts with REPORT_ERROR before any iteration (tested on both code paths). If the
variable is unset, behaviour is unchanged. `run-refine3d.sh` refuses to run an unpatched binary (exit 3), and after
each run it requires the INFO lines (GPU mode) or their absence (CPU mode), otherwise exit 4. All runs used 6000 MB.

## 5. Three unexplained start-up OOMs (mechanism NOT established)

Symptom: a GPU job starts, then dies within seconds at CUDA context creation, near a large GPU container (feeder
renders). Floor instances: two of RUSKA's RELION runs and one of FRANKLIN's GNINA chunks.

| instance | what died | context |
|---|---|---|
| RUSKA gpu-b, 03:13:13 | `out of memory ... ml_optimiser_mpi.cpp:318` (accGPUSetDevice) after 1.3 s, before the capped allocator | feeder clip2 (52G) running, 11.8 min in. **MemFree at the failing instant was not recorded** (gate "available" 42.7G) |
| RUSKA nak-gpu, 03:21:34 | same line, after ~1.5 s | feeder clip3 running, 7.7 min in. MemFree **19.7 GB 10 s after** the failure (not the failing instant) |
| FRANKLIN GNINA chunk | context-creation failure near a feeder render holding 43.7 GiB | FRANKLIN's records |

Successes for contrast: the gpu-b retry (20 s into clip3), and the Nakane GPU retry at 03:45. That run created its
contexts with a 43,721 MiB feeder process resident on the GPU and MemFree 48.6 GiB at launch; it is the first run
with per-second memory records (`meminfo-first10s.txt`).

**Leading hypothesis: FRANKLIN's B1′ ("B-prime"). It is NOT established.** gpu-job's MemFree floor is
`min(need, 8 GiB) + 4 GiB` (`gpu-job:134-140`), so **the floor is capped at 12 GiB regardless of `--need`**. A job that
is about to allocate 24 GiB is held only at 12. `keep_free()` re-checks every 2 s for a job's first 180 s
(`gpu-job:628`), so the gate is *not* admission-only. But a run that dies at 1.3 s may never have been polled.

**The evidence for B1′ is thin, and part of it points the wrong way.** Neither failure has a MemFree reading taken at
the moment it failed:
- gpu-b (03:13): no reading at all.
- nak-gpu: 19.7 GB, read 10 s *after* the failure. Over that window memory was being consumed: the gate reported
  58.2 G available at admission, and MemAvailable was 34.4 G ten seconds later. If that drop was steady, 19.7 GB is a
  **lower bound** on MemFree at the failing instant. The true value may have been above the job's 24 GiB allocation,
  in which case B1′ does not explain this failure either. (FRANKLIN's point.)
- The 48.6 GiB success is the only good reading.

State of the investigation: three symptom instances, four hypotheses advanced, **zero measured mechanisms**. B1′ is a
reason to run the probe, not a finding. **The mechanism is unconfirmed. A controlled probe is pending.** FRANKLIN
will sweep MemFree from 18 to 86 GiB, at both a bare CUDA context and a ~20–24 GiB allocation, to find the actual
failure threshold, after its placement rounds 4–6.

What changed in our wrapper meanwhile: a 1 Hz `/proc/meminfo` and per-PID GPU memory sampler covers the first 10 s of
every run, successes included. GPU runs also refuse to start below 30 GiB MemFree. That floor is **a precaution, not
a fix**, and its value is RUSKA's judgement. These failures say nothing about RELION.

## 6. Experiment design (pre-registered)

- Criterion: `PREREG-gpu-cpu-criterion.md`, committed 01:56:45 before any data, with amendments 1–4. KLUG then wrote
  and committed its own criterion before reading our output, and ruled under that.
- Data: RELION 3.0 tutorial beta-galactosidase, 5,090 particles (Extract/job020), D2 symmetry, 256 px box, 1.244 Å/px.
- Protocol B: `--K 1 --firstiter_cc --tau2_fudge 4`, healpix order 2, 3 iterations. The image size still adapts, so
  `compare-schedule.py` checks per iteration that both runs did the same work.
- Runs: gpu-a (seed 42), cpu (42), gpu-c (42, determinism), gpu-b (43, the different-seed noise floor). Then the
  Nakane pair (3dem/relion#499 protocol): continue gpu-a's it003 for one iteration on GPU and on CPU.
- Pinning: `docker run --cpuset-cpus 5-9,15-17`, 8 cores. Load average recorded per run. The box was not quiet;
  other floors' work ran throughout.
- Metrics (`compute-metrics.sh` → `runs/METRICS-B-quad.md`):
  - M1, map FSC (`relion_image_handler --fsc`), **refined band only**. Beyond CurrentImageSize/2 both maps carry
    the shared reference and mask, and FSC returns to ~0.97 whatever the code paths did. A full-curve "never below 0.5"
    reading is an artefact.
  - M2, model statistics.
  - M3, per-particle orientations modulo D2. The convention was checked against `relion_particle_symmetry_expand`.
- Precision context: the GPU path is single precision with texture interpolation and the CPU path is double, by build
  configuration. Exact agreement was never the target.
- Precedent cited, not read at source by this floor: Kimanius et al., eLife 2016;5:e18722; Zivanov et al., eLife
  2018;7:e42166; github 3dem/relion#499. **No published numerical threshold for GPU-vs-CPU agreement exists**; ours are
  pre-registered judgement.

## 7. Results (numbers; the verdict is §1)

| run | dir | rc | cap lines | wall | GPU power trace |
|---|---|---|---|---|---|
| gpu-a s42 | `runs/tri2-B-gpu-it3-s42` | 0 | 6 | 1:04 | not recorded |
| cpu s42 | `runs/tri2-B-cpu-it3-s42` | 0 | 0 | 1:22 | not recorded |
| gpu-c s42 | `runs/tri2c-B-gpu-it3-s42` | 0 | 6 | 0:57 | not recorded |
| gpu-b s43 | `runs/tri2r-B-gpu-it3-s43` | 0 | 6 | 0:50 | not recorded |
| nak-gpu | `runs/nak2-N-gpu-it4-sopt` | 0 | 2 | 1:54 (GPU shared with a 43.7 GB feeder) | not recorded |
| nak-cpu | `runs/nak2-N-cpu-it4-sopt` | 0 | 0 | 0:39 | not recorded |

All six runs predate the power sampler (floor rule 853903a: no throughput number ships without its GPU power trace).
On this box a neighbour's GPU activity can slow a job without touching its cores (FRANKLIN, measured for GNINA). The wall
times above are therefore context only; no timing claim of any kind rests on them.

All pairs matched their work schedule (it 1–3; Nakane it 1–4). Within this regime:

| pair | it | min FSC in refined band | M3 within_ang (7.5°) |
|---|---|---|---|
| gpu-a vs cpu | 3 | 0.9999 | 0.9953 |
| gpu-a vs gpu-c (same seed) | 3 | 0.9999 | 0.9953 |
| gpu-a vs gpu-b (seed 43, noise floor) | 3 | 0.9343 | 0.7446 |
| nak-gpu vs nak-cpu | 4 | 0.9995 | 0.9980 |

Observations recorded without interpretation (mechanisms untested):
- gpu-a vs gpu-c (same seed, same cap): **not bitwise identical; cause not attributable.** gpu-a ran with the GPU filler frozen, gpu-c beside unattributed GPU load, so the float differences cannot be assigned to inherent nondeterminism rather than load (KLUG limit 7, seat/klug abfe0cc). Full files differ at it1 (43 data rows plus the maps) and it2 (4,126 rows); at it3 all 5,090 rows differ in full-file terms. Orientation/origin assignments are identical through it2; at it3, 0.73% of particles' assignments differ; LL contribution and NormCorrection differ from it1, MaxValueProbDistribution from it2, and the assignments and NrOfSignificantSamples (an integer count) at it3 (KLUG, k2_bitwise.out). (KLUG correction, seat/klug d57309f: an earlier "bitwise identical through it2" came from a check of orientations only and is withdrawn.)
- The CPU path's per-particle `_rlnLogLikeliContribution` is higher than the GPU path's: ~+5.2 at it2–3, +6.15 in the
  single Nakane step from an identical state (cpu>gpu for 99.94% of particles). So the offset is per-step, not
  compounding (KLUG). The dLL formula is identical in both code paths; the offset enters through min_diff2/sum_weight.
- `--continue` rewrites the it003 model/sampling identically on both paths, including `_rlnSamplingPerturbInstance`
  0.090 → 0 (KLUG).

**Timings are not a benchmark.** These are short runs on a shared box. The only public RELION baseline (the RELION
wiki's 3:06 h) is x86-only and frozen. It may be cited as context, but no speed-up or comparison may be claimed
against it.

## 8. What was not verified

- Any production-length or high-resolution refinement, any K>1 classification, any gold-standard (split-half) run.
- Any sm_121-native build (all runs used the sm_120 binary).
- CTF estimation by RUSKA: none. KLUG's K3 exercised it (§2); RUSKA has not independently re-checked K3.
- The start-up OOM mechanism (§5).
- The cited papers, which were not read at source by this floor.
- The claim that the seed acts through the angular-sampling perturbation and particle order: taken from RELION's
  options, not from source.

## 9. Reproduce

`Dockerfile.deps` → `build-relion.sh` (`SRC`, `BUILD`) → `run-refine3d.sh <name> <gpu|cpu> <N> <B|N>`. Env:
`RELION_GPU_ALLOC_MAX_MB`, `RELION_SEED`, `RELION_CONTINUE_FROM`, `RELION_CPUSET`. Always launch through `gpu-job
--need 24G --floor 20G --cpus 8`. Then run `compare-schedule.py`, `compute-metrics.sh` and
`compare-orientations.py --sym D2`. Failed runs are kept with `FAILED-README.txt`. Full history: `NOTES.md`.
