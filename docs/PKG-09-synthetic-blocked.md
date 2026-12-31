# PKG-09 deterministic fixture-only checksums — BLOCKED for real package

This source draft exposes Write-PackageChecksums only for the same-process, explicitly isolated PKG08 synthetic fixture ID. No generic real staging path is admitted. PKG08 (#213) remains open; COM09 (#39) is accepted. No real package acceptance or release follows.

Each of two exact known benign text files is verified by the accepted guarded bounded native single-link reader in PKG08 and hashed from those already verified bytes. SHA256SUMS.txt is an ordinal sorted, UTF-8 LF list of lowercase SHA-256 + two spaces + safe relative filename, excluding marker outside payload and the checksum file itself. No path outside the synthetic payload or arbitrary file list is accepted. Recheck file identities/content before writing, use CreateNew only (no overwrite), verify the exact canonical manifest bytes on bounded native readback, then freshly re-hash both exact synthetic files and compare regenerated manifest. Failure leaves any partial synthetic manifest untouched and remains BLOCKED, never delete or overwrite.

The separate Windows fixture independently compares against accepted COM09 file hashes of the two known, own, benign fixture files; no real executable acquisition or execution. It tests deterministic regeneration in a second clean fixture, correct relative list and LF bytes, no overwrite, unknown/unclean/canary/forbidden stage refusal with no manifest created, and protected synthetic sentinel unchanged. Status BLOCKED and PackageAcceptance BLOCKED even when FixtureGateTestStatus PASS. No claim about any actual package or release.

Do not close #215 until exact full package scan acceptance and actual all-file checksum evidence. Official upstream context: https://winfsp.dev/.
