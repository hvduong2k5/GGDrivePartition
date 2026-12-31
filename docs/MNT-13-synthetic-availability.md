# MNT-13 synthetic availability

Pure fixture evaluator only. Pinned rclone v1.76.1 mount guide commit 90b51bb9bccc1df9ab0edb9524b30345315ab00b, cmd/mountlib/mount.md blob 68443a7f3f4de1cd231d5e2604e70cd28c49dec1 distinguishes foreground Windows mount and unused drive letter. A visible letter alone is not identity proof.

Wait-MountAvailable accepts only synthetic X:, integer timeout milliseconds 1–300000, explicit SyntheticFixture, and bounded JSON array with exact source, elapsedMs, process, identity, letter fields. Source is ggdp_fixture:. Monotonic times start at zero. Deadline equality times out; exit or wrong process identity fails. Unknown or unfinished input does not report readiness. A trace ends at its first terminal sample; appended observations are refused. SyntheticAvailable needs a matching running process and visible letter before deadline. No arbitrary getters, process inspection, sleep, OS, RC or filesystem access.

SyntheticWouldBeAvailable is not real readiness. ActualMountAvailable and ExplorerVerified remain false; ActualAcceptance remains BLOCKED until #119 and separately approved actual Windows process and Explorer visibility/deadline proof. No held executable use. Fixture-only marker is not acceptance.
