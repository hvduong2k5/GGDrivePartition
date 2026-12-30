# PKG-07: license notice bundle

Copy-LicenseNotices accepts the Lite profile and exact signed Rclone v1.76.1 ordinary/vendor archives in the explicitly isolated workspace's upstream/downloads. No caller-supplied staging receipt or UUID is accepted: the function validates the accepted PKG-01 manifest and creates its own new empty PKG-01 UUID only after signed input/copy/postcheck verification. Even a forged old receipt cannot select a target; the internal fresh stage is revalidated and required empty immediately before the exclusive licenses move. Earlier packages and unexpected/nonempty stages are untouched. This creates an independent private license staging output, not an append API for a later package assembly. It performs fresh SRC-07 cryptographic archive verification and accepts only the reviewed release sizes, SHA-256 digests and signer. It uses the accepted standalone safe SRC-08 extractor (only the trusted parser helper is run, never archived source or Rclone) into a new private work tree. The exact reviewed Rclone MIT COPYING blob is independently checked. No arbitrary dependency URL, no license text reconstruction.

The bundle is a new `licenses/` subdirectory of that internally created private staging directory:
- `COPYING` is the exact upstream Rclone MIT text.
- `source/<original relative path>` and `vendor/<original relative path>` preserve standalone notice-like files identified from all ordinary and vendor source, including license directories, conservatively overinclusive across both Lite profiles. Each file is copied as raw bytes and checked for exact SHA-256 and byte count. No line ending, encoding, BOM or notice text changes. Existing output is refused, never overwritten.
- `vendor/modules.txt` is exact signed dependency metadata, not a license.
- `THIRD-PARTY-NOTICES.txt` and `THIRD-PARTY-NOTICES.json` are generated indices: original relative paths, lengths, hashes and candidate module coverage. They do not replace the actual copied license/notice text.

All 270 declared vendor modules from the verified catalog are inventoried. Candidate coverage may be from a module tree or an ancestor directory, clearly distinguished. Missing standalone candidates block acceptance and release; the private inventory remains for review, not a package publication. This is a preservation exercise, **not legal advice or certification of every dependency obligation**. Inline source notices, possible attribution requirements not expressed as standalone files, Go runtime/toolchain terms and profile-specific binary distribution obligations need separate review before release. No unsupported claims about signature of a produced binary.

WinFsp is installed separately from its official distribution; it is not copied or bundled by this task. No credential, config, cache, real user data, executable, build, install, packaging or release. Ordinary fixtures only prove copy/guard behavior; actual Windows issue-token lab must obtain both signed archives, verify bytes/metadata, preserve old staging and protected sentinel, and report actual notice/coverage counts.

Primary sources:
- https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/COPYING
- https://github.com/rclone/rclone/releases/tag/v1.76.1
- https://winfsp.dev/
