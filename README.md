# LeLabs-RELION-GB10

RELION 5 on aarch64 + CUDA 13, sm_121 / GB10 (NVIDIA DGX Spark): a patch for a hang, a build recipe,
and the run that shows it works.

**This is not a fork of RELION.** [RELION](https://github.com/3dem/relion) is written and maintained
by the Scheres group at the MRC Laboratory of Molecular Biology. This repository contains one patch
against upstream, the build configuration needed on this chip, and our evidence. No scientific code,
algorithm or default is changed by the build recipe.

**We are not the first to run RELION on aarch64.** NGC has shipped an arm64 RELION container for
about five years, and arm64 containers are reportedly in circulation on Grace-based clusters. What
follows is about a **specific failure on integrated-GPU (unified-memory) hardware**, which is a
different machine from Grace-Hopper: Grace pairs an aarch64 CPU with a *discrete* sm_90 GPU, while
GB10 is an *integrated* sm_121 part sharing one memory pool with the CPU.

## The bug: RELION can hang the whole machine on a unified-memory GPU

RELION sizes its GPU allocation from the GPU's reported free memory. On an integrated GPU that memory
**is** system memory. RELION over-allocates, and because GPU allocations are invisible to the kernel's
OOM killer, nothing reclaims them:

> **The machine does not kill the process. It wedges.** No SSH, no console, hard power cycle.

There is no error message and nothing implicating the allocator, which is why this is worth a patch
rather than a FAQ entry.

### The patch

`patch/0001-relion-limit-gpu-alloc-on-integrated-gpus.patch` — verified to apply to `3dem/relion`
ver5.1 at `e7823d26`. It checks CUDA's `prop.integrated` flag and, on an integrated GPU, sizes the
allocation from `MemAvailable` instead of from reported free GPU memory. `RELION_GPU_ALLOC_MAX_MB`
remains as a manual override. On a discrete GPU the behaviour is unchanged.

**A withdrawn first attempt is included on purpose.** `patch/WITHDRAWN-*` was environment-variable
only — it did nothing unless you set it. We withdrew it because *the symptom of this bug is a hung
machine with nothing pointing at the allocator, so nobody hits it and then goes looking for an
environment variable.* An opt-in fix for an undiagnosable failure reaches only the people who already
know, who are exactly the people who do not need it.

> **Match the fix's discoverability to the failure's.**

## A second, separate problem: ctffind4

**ctffind4 is a RELION dependency, not RELION**, and the distinction matters for anything you read
here. Debian's packaged arm64 `ctffind` aborts on this machine — in our runs, 24 of 24 attempts —
and an independently published Grace-Hopper report describes a RELION deployment blocked on the same
tool. Container images may bundle a patched build, so *"RELION works on arm64"* and *"the distribution
package is broken"* can both be true. `build/k3-build-ctffind.sh` is what we did about it.

## Evidence

A 3D auto-refinement on this hardware completed in **17 iterations**, exit 0, with a resolution figure withheld (see `evidence/`). The run's 190
output artefacts are hashed in `evidence/`, verified against both the source and the archived copy.

**What we do not claim.** No throughput number, no comparison against any other machine, and no
statement that GPU and CPU code paths agree — we have a pre-registered test for that and it is not
finished. Three iterations at low resolution would not support a production claim anyway.

## Licence and credit

The patch is offered under RELION's own licence (GPL-2.0) and is intended for upstream. RELION is the
work of the Scheres group; ctffind is Alexis Rohou and Nikolaus Grigorieff's. Build scripts here are
Apache-2.0. If you use the patch, cite RELION, not us.
