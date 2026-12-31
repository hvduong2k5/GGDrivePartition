# MNT-17 — pinned synthetic upload observations

Actual runtime acceptance remains BLOCKED because #119 is open. No executable, RC request, credential or network use; input strings only from synthetic fixtures. The exact pinned upstream v1.76.1 source defines vfs/queue item fields name/id/size/expiry/tries/delay/uploading. Expiry may be negative; tries does not establish an error. Stats uses diskCache.uploadsQueued, uploadsInProgress, erroredFiles and outOfSpace. diskCache is absent when cache is off; empty/absent responses or failures cannot be treated as zero. Queue lookup contains active transfers and queued heap items, while Stats counts them separately; since calls are not atomic, disagreement is Unknown.

The parser requires explicit synthetic successful same-VFS observations, bounded strict JSON, exact ordinal top-level/cache/queue keys and source identity, control/format alias denial, exact shapes and numeric/boolean types; duplicate identities, unknown keys or non-finite values fail closed. It outputs only counts and flags. Error if erroredFiles or outOfSpace; Pending if actual queue or transfer counts nonzero; EmptyObserved if both zero and no errors. EmptyObserved is not durable proof or evidence of no open write handles. Vfs inUse is a VFS reference count, not writer count. Real RC queried/authenticated, actual mount, writer handles and durable proof remain false. No files/names/paths/credentials are emitted. Synthetic parse tests are not issue acceptance.

Pinned upstream:
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/vfs/rc.go
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/vfs/vfscache/cache.go
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/vfs/vfscache/writeback/writeback.go
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/vfs/vfs.go
