# Evidence

**The run's per-file hash manifest is deliberately NOT published here.**

A 3D auto-refinement on this hardware completed in **17 iterations**, exit 0, with a resolution figure withheld (see `evidence/`), over 190
output artefacts. Those artefacts are archived and hash-verified locally — against both the source
directory and the archived copy, by a second person who did not make the copy.

**Why the manifest is withheld.** Several of the run's outputs are very small text files with few
plausible contents. **A hash of a low-entropy file is not a seal: anyone can enumerate the
candidates and match.** Publishing the manifest would therefore disclose the contents of files that
are currently sealed for a blinded comparison still in progress.

It will be published with that comparison's result, when the seal lifts. Ask if you need it sooner
to check something specific and we will find a way that does not break the blind.


## Why the resolution figure is withheld too

**The run's final resolution is currently under a blind comparison** — a seat on this project is
judging whether the GPU and CPU code paths agree, and that judgement must not be made by anyone who
already knows the number. **Publishing it here would have broken that blind**, and it was published
here briefly by mistake before this note existed.

The number is not interesting on its own: three iterations at low resolution would not support any
claim about production performance. **What the run establishes is that the build completes and
converges**, which is what this repository is about. The figure ships with the comparison's result.
