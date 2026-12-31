# PERF-05 current-process memory fixture (runtime BLOCKED)

MNT-16 #125 remains open. This component only implements a real Windows current PowerShell process counter observation; it does not measure Rclone or compare Stock, Core, Plus.

- Measure-PrivateBytes accepts an explicit PID and synthetic current-process confirmation. Only the invoking current process ID, with an exact integer type, can pass. Actual work is further restricted to the exact owning hosted Windows pull_request to main (repository, event, runner, anchored -182 branch token). Other environments and unconfirmed/forged PID inputs return BLOCKED and no numeric evidence, without querying another process.
- Uses System.Diagnostics.Process.GetCurrentProcess() and Refresh() to discard cached information before reading PrivateMemorySize64 and WorkingSet64. Private bytes are private committed memory, unavailable for sharing with another process. Working set is resident physical memory pages assigned to the process, which can include shared pages. They are different metrics; there is no assumed ordering or required numerical difference. Neither represents total system RAM or a cache allocation size.
- Record exact Int64 bytes and decimal MiB (bytes / 1048576). Two actual samples may differ due to normal activity; no stability, workload growth, or optimization claim. Synchronous elapsed checks surround local operations; a single OS call cannot be forcibly interrupted. The owning CI process-tree timeout is the hard outer bound. No detached process or worker; no arbitrary PID lookup, user-process enumeration, executable launch, mount, network, or input data/file read/write.
- The unit verifies typed PID/scope refusals, actual own PID, positive bytes from two separate Windows current-process property observations, distinct metric semantics, and MiB arithmetic. Non-owning contexts explicitly skip actual measurement. Actual marker carries only numeric counters and safe booleans if both actual observations succeed, otherwise blocks. Overall status remains BLOCKED due to absent accepted runtime evidence and #125.

Official references:
- https://rclone.org/commands/rclone_mount/
- https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.privatememorysize64
- https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.workingset64
- https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.refresh
