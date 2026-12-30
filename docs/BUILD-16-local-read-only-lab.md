# BUILD-16 command inventory and local read-only mount lab

**#94 and #28 accepted. Separate new approval and actual Windows lab required.** #28 accepted ENV-08 proof report e11b7064482adcfa2149e9ef5748170f711d59e9, exact runtime 808aca0538f1190cbf1fb3576c5a622c67994639, actual run 52763869585. The ordinary Windows test is fixture only; never installs a driver, executes Rclone or mounts a filesystem.

Separate workflow-dispatch from main, exact reviewed branch/SHA with 096 token, confirmation `BUILD16-LOCAL-READONLY-MOUNT-WINFSP-THREE-ARTIFACTS`. Explicit new approval necessary. GitHub-hosted Windows 2025 x64 disposable VM only; no personal machine, no preexisting product, no elevation tricks. Network is limited by command scope to read-only official GitHub retained artifact retrieval and signed pinned WinFsp release retrieval/verification; NOT an OS firewall guarantee. No Rclone remote, sync/bisync execution, RC server, Drive, OAuth, user account, network mount, user cache/config, persistent system changes outside the hosted VM, release or executable upload.

Verify all three prior exact retained ZIP identities and actual EXE SHA/size with accepted #88 source; exact transport helper bodies from accepted BUILD-08 runtime da41465ce4551b84ae71a7df2b735346da2443d5. Verify fresh #90 PE and exact accepted #94 actual version rows (report blob 5182025a926665bb4f2e19120a73edf14f7b7aa6, canonical SHA256 36cbc67f3af16e04a2bcd697d0453bc3d91207b28d9c052a0ecd937b572b3496, 10490 bytes, 206 LF; manual 52813905748, final stable retest 52814604539); clear token before installer or executable.

Install only official 2.2.26323 MSI pinned SHA256 36CE01F9EEDBBE6842B7FB4BEDC79D7D4F71983E8ACEB6877B46A07B331C7E19, exact Authenticode publisher, verified signed feature table F.Main/F.User (Core)/F.Developer, private admin image, independent signed sample digest matching accepted ENV-08 FC6674C1F6FD66185B177017E79446303E939BA934B52B35B657FB3DE5D5A60D. Exact no-restart install only in already-admin disposable runner. No uninstall or machine reconfiguration beyond this temporary VM; no retries after installer failure.

For each exact Stock, Core, Plus in sequence:
- Fixed local root help `<verified EXE> --config <private empty config> --help`. Parse locked Rclone `Available commands:` rows, not prose. Required mount/config/version/help. Stock is deliberate positive control: sync/bisync public because upstream; both Lite variants must omit them. No sync/bisync executed. Windows `mount` is cmount's public name.
- New synthetic one-file source directory within dedicated approved workspace, fresh private config/home/cache/temp. Select unused D:–Y: from full read-only MNT-03 inventory; never reserve/remap foreign drive. Root-only command: `<verified EXE> --config <private empty config> mount <absolute local source> <unused letter> --read-only --vfs-cache-mode off --volname <unique GGDP label> --log-level ERROR`.
- Dedicated helper detaches **its own** console, allocates fresh console, launches exact EXE in new process group with typed quoted arguments, no inherited handle or shell. Parent bounded helper timeout; actual child 20s mount readiness, exact FUSE-rclone filesystem + unique volume label before any mounted read/write attempt. Require exact bounded fixture read/hash, attempted **new synthetic filename only** denied with access denied or write protect, reread identical. No touching other volumes.
- Graceful targeted CTRL_BREAK_EVENT to its nonzero own process group, no broadcast/shared shell; verify process exits (0 natural or 1 pinned Rclone Windows interrupt), letter disappears in bounded time and full inventory proves free. A failure may terminate only owned child process as cleanup and **cannot count as PASS**. Never net use/delete, mountvol /D, kill by executable name or force-unmap. Preserve original fixture/config, all input EXEs and protected sentinel. Any residual mapping blocks; runner discarded.
- Actual only JSON evidence of per-profile public commands, hashes, read/write refusal/unmount and installation metadata. This proves local read-only WinFsp mount, not Google Drive auth, real network mount, write-back, Zalo, performance or production compatibility.

Primary sources:
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/help.go
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/cmount/mount.go
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/mountlib/mount.md
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/lib/atexit/atexit_other.go
- https://github.com/winfsp/winfsp/blob/v2.2/src/dll/fuse/fuse.c
- https://learn.microsoft.com/windows/console/generateconsolectrlevent
- https://learn.microsoft.com/windows/win32/procthread/process-creation-flags
