# ENV-08 disposable WinFsp runtime acceptance

Manual workflow only. Do not run on a personal PC or self-hosted runner, and do not enable it in ordinary PR CI. Actual user-approved scope is a fresh isolated, GitHub-hosted x64 Windows VM, official WinFsp 2.2.26323, required Core and optional Developer files only. No Kernel Developer/Cygwin feature, no account credentials, no elevation tricks, reboot, or driver policy modifications. A preexisting WinFsp install is rejected.

Sources:
- https://winfsp.dev/rel/ (official Developer/MEMFS Quick Start).
- https://github.com/winfsp/winfsp/blob/v2.2/build/VStudio/installer/Product.wxs (verified Feature IDs F.Main/F.User/F.Developer; F.KernelDeveloper/F.Cygfuse not selected).
- https://github.com/winfsp/winfsp/blob/v2.2/tst/memfs/memfs-main.c (direct MEMFS -F filesystem identity, -m mount letter).
- https://github.com/winfsp/winfsp/releases/tag/v2.2 and accepted ENV-07 evidence (pinned official package SHA-256 and NAVIMATICS LLC Authenticode).

Dispatch workflow from main only. Confirmation string: ENV-08-WINFSP-2.2.26323-CORE-DEVELOPER. Supply reviewed_sha equal to the independently reviewed 40-character commit at the fixed issue-28-env-08 branch head. The workflow and runtime each verify checkout branch and exact commit before package or driver actions; evidence records dispatcher main commit separately from the tested branch/head. If the branch advances after review, the job fails closed. Script verifies pinned MSI and exact accepted signer before every MSI invocation. Reads signed MSI Feature table. The administrative image operation /a extracts the official package in private runner temp only; sample hash is derived from this separately extracted, validly signed WinFsp sample. Installer /i /qn /norestart ADDLOCAL=F.Main,F.User,F.Developer must complete with exit 0. Reboot requested, missing privilege, driver/sample/signature/digest ambiguity or any timeout blocks the test. No bypass, no upgrade.

After install, validate driver/launcher and installed MEMFS signature/publisher and equality to extracted sample SHA-256. Choose unused D:–Y: using full local/subst/net inventory, recheck before launch. Mount unique filesystem name. Only a bounded child whose drive filesystem identity matches the random name can create one fresh RAM-only fixture; read it and compare exact SHA-256. Stop only the owned process and verify mount disappearance. Dispose VM; no modification of user data, no production mount. Evidence consists of actual JSON/test marker and CI run/artifact, no MSI/sample binaries.

**Acceptance:** ENV-08 LIVE PASS requires verified official package + Developer sample provenance, installed driver, actual visible owned mount, successful write/read/hash, and disappearance after stopping the owned process. Normal read-only unit green or unavailable/blocked workflow is not accepted.
