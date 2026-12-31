# PKG-13 — deterministic release notes draft (BLOCKED)

`Write-ReleaseNotes` reads only four pinned, bounded, exact tracked historical evidence records: BUILD-13 manifest and report, PERF-01 size report, BUILD-16 local mount report. The native single-link/reparse-safe checked reader and exact canonical checkout verification are reused from accepted PKG-01/PATCH-02/PATCH-10; no caller file/path or runtime report substitution. It emits deterministic draft text and measurement rows in memory, not a released file. No package, network, EXE, mount or account action. A mismatch refuses the draft.

Historical build size (raw logical EXE bytes) and historic local read-only Windows/WinFsp synthetic success are explicitly separated from real Drive, production Windows, restoration, tuning, RAM/cache and security/release status. An old successful isolated local mount does not establish user machine or cloud success. The historical file hash is not a security verdict. WinFsp remains a separate official dependency: https://winfsp.dev/.

Required #207, #185, #197 are open as of this staged snapshot. #93 and #192 are accepted. This is not an exhaustive live issue list and does not claim a release candidate. Once those dependencies and security/release gates are genuinely accepted, replace the fixed historical draft with reviewed current evidence and a private package-owned output; actual release notes acceptance must be tested. No personal config, caches or credentials, no unsupported signature claim.

Fixture tests pin actual accepted historical records, check repeatable byte-equivalent draft text and rejection of malformed/altered in-memory metadata. Ordinary unit execution is not a package or release acceptance. Overall issue status BLOCKED.
