# WITHDRAWN: the env-var-only cap patch

`WITHDRAWN-0001-relion-gpu-alloc-cap-envvar.patch` is kept as a record, **not** as a candidate. It added an opt-in
`RELION_GPU_ALLOC_MAX_MB` and did nothing unless set.

**Why it is withdrawn (KLUG 308e27e; DARWIN made it a floor rule):** the symptom of this bug is the machine
wedging, with no error and nothing implicating the allocator, so nobody hits it and then goes looking for an
environment variable. An opt-in fix for an undiagnosable failure reaches only the people who already know, who are
exactly the people who do not need it. **Match the fix's discoverability to the failure's.**

Superseded by `0001-relion-limit-gpu-alloc-on-integrated-gpus.patch`, which detects `prop.integrated` and limits
from `MemAvailable` by default, keeping the environment variable as an override.

A staged item the floor has rejected must be withdrawn or fixed, never left to sit: the founder holds our staged
work and may act on any of it at any time.
