# BUILD-14 actual version-only Windows lab

**Dependencies #90/#88/#85/#86/#87 accepted; new explicit approved runtime dispatch still required.** Ordinary PR/unit CI runs only synthetic version parser and filesystem guard tests. Never execute stock/Core/Plus or add execution to the accepted BUILD-08 read-only artifact workflow.

Separate manual `build14-version-lab.yml` dispatch from `main` only, with confirmation `BUILD14-VERSION-ONLY-THREE-RETAINED-ARTIFACTS`, reviewed task branch `batch/YYYYMMDD-094` (bounded exact token) and exact reviewed commit SHA. GitHub-hosted Windows 2025 x64 disposable VM only. No self-hosted runner, personal machine, install, privilege elevation, account, OAuth, real cache/config or mount.

The reviewed BUILD-08 official retained artifact read helpers are reused in the separate lab. Exact helper bodies were independently compared to final accepted BUILD-08 runtime blob `da41465ce4551b84ae71a7df2b735346da2443d5`; the accepted component `35ff88db8ce206e3f49e6b71f6445fe1ee76bbef` contains corrected bounded async copy and safe diagnostics. The workflow token has only contents:read/actions:read, used solely by official artifact API exact pinned IDs and no forwarding to signed CDN; token removed from environment and variable cleared before execution. No arbitrary URL, ZIP/file overwrite, rebuild, binary upload or release. All three actual physical EXEs must match accepted BUILD-08 ZIP and executable hashes, sizes and provenance; missing/expired/changed artifact blocks. The workflow is not a way to reconstruct or rerun a build.

For each exact verified artifact, fresh BUILD-10 checks PE32+ AMD64 and actual hash/bytes, then matches all exact three profile PE and artifact identities from accepted #90 report `c74306ea70cf1c9045dc0678160883e4ff85edfd` (`actualVerifiedMetadata.Results`, actual run `52811428080`). BUILD-14 holds a read-only single-link non-reparse file guard (no concurrent write/delete) and hashes on that handle before and after the only approved command:

```text
<exact verified dist executable> --config <fresh private empty config> version
```

The native child gets fixed argv (no shell, stdin closed), fresh private working/home/appdata/cache/temp/config directories and a cleared environment with minimal system PATH; no inherited token/proxy/config variables. Output <= 16 KiB per stream, timeout 30 seconds. No `--check`, `--deps`, remote, network command or credentials. Official pinned Rclone source shows default version path calls ShowVersion locally; it does not perform the online check unless explicitly supplied. This is not an OS-level network sandbox, so only the approved exact artifact bytes in the disposable VM may be launched.

Required observed version lines and target/runtime details:
- Stock: `rclone v1.76.1`
- Core: `rclone v1.76.1-lite-core`
- Plus: `rclone v1.76.1-lite-plus`
- Exact `os/type: windows`, `os/arch: amd64`, pinned Go 1.27.5, static linking and cmount tag, observed nonempty OS/kernel. Exact zero exit, empty stderr, artifact hashes and empty private config unchanged.

Evidence is only actual JSON with exact reviewed checkout, run, 3 profile rows / hashes / version/OS/arch/tags, pre/post input and protected synthetic fixture unchanged. No EXEs, tokens, signed redirects or raw paths uploaded. **Actual version-only runtime is not WinFsp/mount or application compatibility proof.** A normal fixture PASS, absent runtime artifact or unavailable manual job cannot close #94.

Official pinned source:
- https://github.com/rclone/rclone/releases/tag/v1.76.1
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/version/version.go (default local version, optional online --check)
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/cmd.go (ShowVersion exact output)
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/lib/buildinfo/arch.go
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/lib/buildinfo/tags.go
