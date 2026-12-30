# MNT-08 config permissions preflight

`Test-ConfigPermissions -Path <profile.config> -Profile <Read-MountProfile result> -WorkspaceRoot <explicit private workspace> -LabRoot <approved parent> -ProtectedRoots @(<explicit protected paths>) -Status ([ref]$status) -Details ([ref]$details)` returns a Boolean and safe status/details. It follows accepted AUTH-01's explicit canonical private `workspace/config/<name>.conf` path; file must already exist, exact ordinary local NTFS file, outside the repository and cache, not on the requested mount letter, no reparse points or hardlinks. No default config discovery, environment fallback, actual remote lookup or Rclone launch.

Native Windows `CreateFileW` opens only READ_CONTROL and FILE_READ_ATTRIBUTES, with OPEN_REPARSE_POINT and single-link ordinary-file check. `GetSecurityInfo` queries only owner/DACL using that handle; no FILE_READ_DATA, no config byte read or hash, no SID/path printed, no ACL mutation or privilege elevation. The checker conservatively refuses null/unsupported DACLs, untrusted owner, absent current-account read rights or relevant deny ACEs. It trusts direct current account and LocalSystem file grants only; all other effective direct/inherited file grants are flagged, including group grants. It also refuses unapproved modification/replacement grants on the config directory and workspace root. No automatic chmod/Set-Acl, no secret logging.

ACL checks are not absolute access guarantees: Windows privileged administrators/backup privileges may still take ownership or access data; inherited and future permissions may change, and a private authorized local workspace is required. A successful read ACL check is not proof of write/refresh permissions, authentication, or mount readiness. Config encryption is **UnknownNotInspected** because content must not be read; ACLs and Rclone's reversible obscured passwords are not evidence of encryption. Review configuration encryption separately in a user-approved flow. No assertion that any real config is encrypted or unencrypted.

Only the Windows unit test creates and changes ACLs on newly created disposable synthetic files/directories. It verifies the normalized profile and AUTH-01 explicit plan, positive restrictive real NTFS DACL and actual explicit/inherited broad grants, current-account deny, directory/workspace broad modification, missing/incorrect-case/outside/cache-overlap/hardlink refusals, and unchanged synthetic config SHA/ACL/protected sentinel. No real config, account, secret or cache is read or modified.

Primary sources:
- https://rclone.org/commands/rclone_mount/
- https://rclone.org/docs/#configuration-encryption
- https://rclone.org/commands/rclone_obscure/
- https://learn.microsoft.com/windows/win32/api/aclapi/nf-aclapi-getsecurityinfo
- https://learn.microsoft.com/windows/win32/fileio/file-security-and-access-rights
