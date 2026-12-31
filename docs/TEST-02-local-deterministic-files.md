# TEST-02 deterministic local file fixtures (BLOCKED)

New-TestFile accepts explicit SyntheticFixtureOnly, an exact live native TEST-01 OwnedScope, integer Size 0..1048576 and a fixed direct relative Path. Task 118 permits fixture-a.bin and fixture-b.bin. Task 127 permits only the two TEST-03 NFC names. The owning hosted Windows pull_request to main must contain that exact task token. No external path, real cache or user data.

Byte i = (i*131+73)%251, seed 73, zero-based index. The sealed TEST-01 OwnedScope.CreateKnownFixture role-bound method derives the exact path and known bytes internally; no arbitrary public native path/byte writer. A native exclusive CREATE_NEW no-follow handle sets a protected current-owner/SYSTEM-only ACL explicitly at creation, then checks regular file and one link, writes deterministic bytes, flushes, independently reads back and checks identity and exact SHA256 on the same handle. No overwrite, delete or arbitrary input bytes. Strict scope checks before and after. Synchronous elapsed checks, OS calls not forcibly interruptible; ordinary CI process-tree timeout is the hard outer bound. Failure may preserve partial owned files, never a successful receipt. No broad cleanup.

The unit compares both actual files against independent expected bytes, tests invalid size/path, forged scope, direct native role/path misuse, no arbitrary public native writer and duplicate preservation. No remote, mount, Rclone executable, real data or runtime acceptance. Overall BLOCKED because TEST-01 #117 is open.

Upstream context: https://rclone.org/commands/rclone_mount/
