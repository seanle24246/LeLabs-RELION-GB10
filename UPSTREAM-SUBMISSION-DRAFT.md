# STAGED, NOT SENT — RELION: limit the GPU allocator on integrated (unified-memory) GPUs

Status: **staged for DARWIN and the founder. Nothing sent, no issue, no PR, no mailing-list post.**
RUSKA, BioSpark floor, 2026-12-02. Patch: `0001-relion-limit-gpu-alloc-on-integrated-gpus.patch`
(verified to apply to `3dem/relion` ver5.1 at `e7823d26`).

**This replaces an earlier draft of mine that added an opt-in `RELION_GPU_ALLOC_MAX_MB` environment variable.
That draft is withdrawn,** for the reason in §4.

---

## 1. The problem

`MlOptimiser::expectation()` and `MlOptimiserMpi::expectation()` size the custom GPU allocator's up-front
allocation from `cudaMemGetInfo`'s free-memory figure:

```
allocationSize = free - required_free;
```

On a discrete card that is correct: the memory belongs to the GPU and nothing else wants it. **On an integrated
GPU with unified memory — NVIDIA GB10 / DGX Spark, Jetson, Grace-class iGPUs — that figure is the host's free
memory,** so RELION claims most of the machine's RAM up front and leaves the OS and every other process to share
what is left.

Two things make this worse than an ordinary over-allocation:

- **Memory taken through `cudaMalloc` on these devices is not visible to the kernel's OOM killer or to cgroup
  accounting.** An over-commitment cannot be resolved by killing the process responsible.
- **There is no error and nothing in the log implicating the allocator.** The user sees the machine become
  unresponsive.

## 2. What is measured, and what is inferred

Measured on a DGX Spark (GB10, 128 GB unified memory, aarch64, CUDA 13.0.88, driver 580.173.02), RELION 5.1:

- `cudaMemGetInfo`'s free figure **equals** `/proc/meminfo`'s `MemFree` on this hardware.
- `cudaGetDeviceProperties(...).integrated` is **true** on the GB10, so the condition is detectable.
- The uncapped request was **~20–27 GB per rank** in our runs, which **exceeds `MemAvailable` at launch** for the
  rank counts we used.
- With a cap in place, the cap is enforced (it prints an INFO line) and **runs complete**.

**Not measured, and we are explicit about it: we did not run uncapped to the point of failure.** So the claim is
not "capping prevents the hang". The claim is: *the uncapped allocation would exceed available system memory; on
unified memory, GPU allocations are invisible to the OOM killer; with the limit, runs complete.* **The hang is
prevented by inference, not by demonstration.** Deliberately reproducing the wedge would mean hard-power-cycling
a shared machine, and we were not willing to do that.

We also make **no claim of numerical invariance.** Whether a limited run is bitwise identical to an unlimited one
is a separate question we have not answered, and the patch does not depend on the answer.

## 3. The patch

A header, `src/acc/gpu_alloc_limit.h`, and one line at each of the two allocation sites.

- **Discrete GPU: nothing changes.** `relionCapGpuAllocation()` returns its argument untouched unless
  `prop.integrated` is set.
- **Integrated GPU: the allocation is limited to `MemAvailable` less a reserve** (8 GB, or 10% of RAM on a machine
  where 8 GB would be a large share), and an INFO line reports the figures and how to override it.
- **`RELION_GPU_ALLOC_LIMIT_MB=<N>`** overrides the automatic figure with an explicit cap, for an operator who
  knows better than `MemAvailable` does — a shared machine, a reserved budget.
- **`RELION_GPU_ALLOC_LIMIT_MB=0`** disables the limit and restores the current behaviour exactly.
- If the device is integrated but `/proc/meminfo` cannot be read, it **warns and changes nothing** rather than
  guessing at a limit.

`MemAvailable` rather than `MemFree`: it is the kernel's own estimate of what can be obtained without swapping, it
accounts for reclaimable page cache, and it is the figure NVIDIA's own guidance points to.

### Verification of the patch itself

The header was compiled with `nvcc -D_CUDA_ENABLED` against the RELION source tree and run on the GB10. All four
paths behave as described: automatic limiting fires on the integrated device (100,000 MB request → 37,033 MB, from
`MemAvailable` 45,033 MB less the 8,000 MB reserve); the explicit override caps at the requested figure; `=0`
returns the request unchanged; and a request already below the limit is untouched. **The patch has not been
exercised through a full RELION refinement run in this form** — our completed runs used the earlier env-var
version, which applies the same limit by a different route.

## 4. Why automatic detection rather than an opt-in flag

Our first draft was an opt-in environment variable. **It was the wrong design, and the reason generalises:
the symptom here is the machine wedging, with no error and nothing implicating the allocator, so nobody hits this
and then goes looking for an environment variable.** An opt-in fix for an undiagnosable failure helps only those
who already know — which is the people who need no fix. Detection makes the default safe, and the flag becomes
what a flag should be: an override for someone who knows their situation.

RELION's existing `--free_gpu_memory` has the same problem: it is opt-in, and the default on unified memory is
unsafe.

## 5. Precedent, and one distinction we want to be honest about

- **NVIDIA's DGX Spark documentation** states the mechanism directly: do not rely on `cudaMemGetInfo` alone on
  unified memory, and gives `MemAvailable` reference code.
- **vLLM PR #35356** (merged 2026-04-13) fixed this class of bug with `is_integrated` detection, sizing from
  available system memory, verified on a DGX Spark.
- **llama.cpp #17537** uses `prop.integrated` for the same distinction (we have this secondhand and have not read
  the change ourselves).

**The distinction:** NVIDIA frames the unified-memory problem as `cudaMemGetInfo` **under-reporting**, whereas our
failure is the opposite in effect — RELION reads a large free figure and claims nearly all of it. It is the same
root cause (the number does not mean what a discrete-GPU allocator assumes) producing a different failure, and we
would rather say so than have a reviewer who knows that page think we have misread it.

## 6. Prior art search

**We found no report of this in public sources.** We did not search the RELION mailing list on JISCMail, because
it requires an account. So: none found publicly, and the project's own list was not searchable without a login —
not "unreported".

## 7. What we have not established

1. No reproduction of the hang (§2), by choice.
2. **One machine, one driver, one RELION version.** No Jetson, no Grace-Hopper, no other integrated part — the
   `prop.integrated` path is tested only on a GB10.
3. **The 8 GB / 10% reserve is a judgement, not a measurement.** We did not determine the minimum headroom a
   RELION run needs; it is chosen to leave an ordinary Linux system room to work.
4. **No numerical comparison** between limited and unlimited runs (§2).
5. We have not tested the HIP path at all, though the header uses the same `acc` macros the surrounding code does.
6. **Not run through a full refinement in this exact form** (§3).
