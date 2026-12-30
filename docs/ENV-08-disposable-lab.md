# ENV-08 isolated runtime acceptance (not enabled by this PR)

**Current status: BLOCKED for runtime.** Normal PR CI runs fixture/read-only inventory assertions only. The unit runner's exit zero is not a successful mount.

Before activating a separate manual GitHub Actions job, obtain the repository owner's explicit approval for an ephemeral Windows VM and the precise WinFsp package. Never run this on a developer/user's existing machine, and never add this runtime step to ordinary pull request checks. Do not use a self-hosted runner. Use only checkout of reviewed code, no project secrets, minimum `contents: read`, and job timeout <= 5 minutes. Have the approved disposable lab prepared with the verified **Developer** WinFsp installation (ENV-07); this PR does not install, start or modify a driver. Recheck the installed sample Authenticode and independently reviewed SHA-256; do not take a hash from an untrusted executable or bypass a failed identity check.

After approval and preparation, this is the proposed **manual-only** step (not a workflow, not executed):

~~~yaml
- name: Approved disposable MEMFS acceptance
  shell: pwsh
  timeout-minutes: 2
  env:
    GGDP_APPROVED_WINFSP_LAB: ENV-08
  run: |
    # Replace only after independent package/sample verification.
    pwsh -NoProfile -NonInteractive -File tests/runtime/ENV-08.Lab.ps1 -ApprovedDisposableLab -ExpectedSampleSha256 '<reviewed SHA256>'
~~~

The sample must exist and an unused letter must be visible immediately before launch. A bounded read-only mount check must succeed, and the drive must disappear after terminating only the owned process. Always discard the runner afterward; no registry edits, installation, UAC bypass, force-unmount or cleanup of unrelated services. Preserve only actual JSON evidence, job logs, commit/blob IDs, runner platform and approved hash; do not upload MSI or sample binaries. A disabled step, a missing WinFsp sample, a failed signature, timeout, or a green fixture job alone **cannot** close #28.

Sources: [WinFsp Quick Start](https://winfsp.dev/rel/), [official registry settings](https://github.com/winfsp/winfsp/wiki/WinFsp-Registry-Settings), [official repository](https://github.com/winfsp/winfsp).
