# PKG-04 — draft example profile (BLOCKED)

The function `Copy-ExampleMountProfile -BuildProfile core|plus` returns data-only draft JSON and never copies a file. It is intentionally not mounted or usable as a deployment profile. The object mirrors the field names/types in accepted MNT-01 (#107), pinned source blob b005ebb545e96d5c4b5ebdb42a5e3e49b8667f8c. No actual profile, credential, directory or live data is accepted. Fixed placeholder text, X: and zero byte values are examples of schema shape, not recommended settings. Even numeric placeholders are not tuned.

PKG-01 (#192) was accepted for private staged directories. TUNE-07 (#205) remains open, so no safe selected lightweight profile exists in accepted evidence. The eventual `mount-profile.example.json` must be derived from that accepted selected profile, replace personal paths and remotes with placeholders, and be validated in a fresh private stage before package acceptance. No user configuration, cache, or credentials may be bundled. WinFsp is a separate official dependency: https://winfsp.dev/.

The fixture exercises only data generation, exact schema placeholder validation and accepted source pin; it does not launch rclone, mount anything, write an example to staging or establish release readiness. Ordinary CI may verify the fixture; PKG-04 remains BLOCKED.
