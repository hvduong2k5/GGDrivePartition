# MNT-16 synthetic mount status

Pure state mapper over bounded intentional fixture JSON. Pinned rclone v1.76.1 mount guide commit 90b51bb9bccc1df9ab0edb9524b30345315ab00b, cmd/mountlib/mount.md blob 68443a7f3f4de1cd231d5e2604e70cd28c49dec1.

Get-MountStatus accepts explicit SyntheticFixture and exact JSON fields source, pid, remote, cache, timestamp, process, identity, letter, readProbe. Only fixed invented PID 4242, alias ggdp_fixture:, relative cache/fixture and strict UTC timestamp reach output. Mounted requires running, matching, visible, readable; Offline requires running and matching with absent letter and unattempted probe, or visible with unavailable read; Stopped requires matching exited process, absent letter and unattempted probe. Error covers wrong, unknown, failed, inconsistent or malformed input. Malformed inputs expose no PID, labels or timestamp.

All states are mocks only. ActualMountStatusVerified false and ActualAcceptance BLOCKED. #122 is open; bounded independently authorized real Windows health evidence required for acceptance. No runtime probe, EXE, RC, user path, credentials, cache change or remote access.
