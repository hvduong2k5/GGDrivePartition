#requires -Version 7.2
# REST-04: authenticated, memory-only synthetic config read for GGDPCFG1.
# Locked upstream config documentation:
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/docs/content/commands/rclone_config.md
# The accepted REST-03 backup envelope is NOT a native Rclone config file.
# Decrypt only into a bounded array within a compiled helper. No string
# containing decrypted input or passphrase leaves the helper, no plaintext
# on disk, no process invocation, no password environment variable or log.
function Initialize-Rest04ReadableType {
    if ('Ggdp.Rest04.Readable' -as [type]) {return}
    Add-Type -TypeDefinition @'
using System;
using System.Buffers.Binary;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Text;
#pragma warning disable SYSLIB0053
namespace Ggdp.Rest04 {
    public static class Readable {
        private const int Header = 44;
        private const int Tag = 16;
        private const int Iterations = 600000;
        private const int MaxPlaintext = 1024 * 1024;
        private static readonly byte[] Magic = Encoding.ASCII.GetBytes("GGDPCFG1");
        private static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
        // Throw only a constant refusal. The caller never receives arbitrary
        // plaintext, section names, provider fields or cryptographic errors.
        private static CryptographicException Refused() {
            return new CryptographicException("REST-04 authenticated synthetic config refused.");
        }
        private static void CheckDeadline(Stopwatch clock, int milliseconds) {
            if (clock.ElapsedMilliseconds >= milliseconds) throw Refused();
        }
        private static byte[] Derive(SecureString passphrase, byte[] salt) {
            if (passphrase == null || passphrase.Length < 20 || passphrase.Length > 256) throw Refused();
            IntPtr charsPtr = IntPtr.Zero;
            char[] chars = new char[passphrase.Length];
            byte[] utf8 = null;
            try {
                charsPtr = Marshal.SecureStringToGlobalAllocUnicode(passphrase);
                Marshal.Copy(charsPtr, chars, 0, chars.Length);
                utf8 = Utf8.GetBytes(chars);
                return Rfc2898DeriveBytes.Pbkdf2(utf8, salt, Iterations, HashAlgorithmName.SHA256, 32);
            } finally {
                if (utf8 != null) CryptographicOperations.ZeroMemory(utf8);
                Array.Clear(chars, 0, chars.Length);
                if (charsPtr != IntPtr.Zero) Marshal.ZeroFreeGlobalAllocUnicode(charsPtr);
            }
        }
        // The only accepted section name is fixed by the REST-03 synthetic
        // fixture. Encryption format and bytes are exactly REST-03 v1.
        public static string Authenticate(Stream stream, SecureString passphrase, int milliseconds) {
            if (stream == null || !stream.CanRead || !stream.CanSeek || milliseconds < 1000 || milliseconds > 30000) throw Refused();
            byte[] envelope = null, key = null, plain = null, expected = null, salt = null;
            var clock = Stopwatch.StartNew();
            try {
                long length = stream.Length;
                if (length < Header + Tag + 1 || length > Header + Tag + MaxPlaintext) throw Refused();
                envelope = new byte[(int)length];
                stream.Position = 0;
                int offset = 0;
                while (offset < envelope.Length) {
                    CheckDeadline(clock, milliseconds);
                    int remaining = Math.Max(1, milliseconds - (int)clock.ElapsedMilliseconds);
                    var pending = stream.ReadAsync(envelope, offset, Math.Min(65536, envelope.Length - offset));
                    if (!pending.Wait(remaining)) throw Refused();
                    int count = pending.GetAwaiter().GetResult();
                    if (count <= 0) throw Refused();
                    offset += count;
                }
                if (stream.Length != length) throw Refused();
                ReadOnlySpan<byte> h = envelope.AsSpan(0, Header);
                if (!h.Slice(0, 8).SequenceEqual(Magic) ||
                    BinaryPrimitives.ReadUInt32LittleEndian(h.Slice(8, 4)) != Iterations) throw Refused();
                uint plainLength = BinaryPrimitives.ReadUInt32LittleEndian(h.Slice(12, 4));
                if (plainLength < 1 || plainLength > MaxPlaintext || length != Header + Tag + (long)plainLength) throw Refused();
                CheckDeadline(clock, milliseconds);
                salt = h.Slice(16, 16).ToArray();
                key = Derive(passphrase, salt);
                plain = new byte[(int)plainLength];
                using (var aead = new AesGcm(key)) {
                    aead.Decrypt(h.Slice(32, 12), envelope.AsSpan(Header, (int)plainLength),
                        envelope.AsSpan(Header + (int)plainLength, Tag), plain, h);
                }
                CheckDeadline(clock, milliseconds);
                // Only the known exact REST-03 synthetic local config is
                // accepted. No arbitrary INI parser or unknown-name output.
                expected = Utf8.GetBytes("[rest03-fixture]\ntype = local\n");
                if (!CryptographicOperations.FixedTimeEquals(plain, expected)) throw Refused();
                return "rest03-fixture:";
            } catch (Exception) {
                // Deliberately indistinguishable malformed versus wrong key.
                throw Refused();
            } finally {
                if (plain != null) CryptographicOperations.ZeroMemory(plain);
                if (key != null) CryptographicOperations.ZeroMemory(key);
                if (envelope != null) CryptographicOperations.ZeroMemory(envelope);
                if (expected != null) CryptographicOperations.ZeroMemory(expected);
                if (salt != null) CryptographicOperations.ZeroMemory(salt);
            }
        }
    }
}
'@ -ErrorAction Stop
}

$script:Rest04RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Read-Rest04TrackedPin {
    param([string]$Root,[System.Collections.IDictionary]$Pin)
    # Only caller's fixed reviewed repository pins, never an arbitrary
    # user-supplied path. Resolve each exact child only after its parent.
    $segments=$Pin.Path.Split('/')
    if ($segments.Count -lt 2) {throw 'REST-04 invalid tracked pin.'}
    $parent=$Root
    for ($i=0;$i -lt $segments.Count;$i++) {
        $directory=($i -lt $segments.Count-1)
        $next=Resolve-Patch02ExactChild -Parent $parent -Name $segments[$i] -Directory $directory
        if (![string]::Equals($next,[IO.Path]::Combine($parent,$segments[$i]),[StringComparison]::Ordinal)) {throw 'REST-04 tracked pin path changed.'}
        $parent=$next
    }
    if (!(Test-PathWithinWorkspace -Path $parent -WorkspaceRoot $Root)) {throw 'REST-04 pinned tracked root escaped.'}
    $reader=Get-Patch02ReaderType
    $bytes=$reader::ReadBounded($parent,65536,5000)
    return ,(ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $bytes -ExpectedBytes $Pin.Bytes -Newlines $Pin.LF -ExpectedBlob $Pin.Blob -ExpectedSHA256 $Pin.Sha256 -Kind $Pin.Kind)
}
function Get-Rest04AcceptedDependency {
    # Actual raw #173 completed, source evidence and final exact retest
    # verified separately. The source report remains immutable by design.
    $reportPin=@{Kind='REST-03-report';Path='reports/rest/REST-03.json';Blob='5cc702d68fc3247fd6b905d62aafe33f9f1a51d0';Sha256='4782779ecf0f2f33813e55ef954b271c2d8123a9621b914199c6ba856299eb5d';Bytes=3032;LF=47}
    $producerPins=@(
        @{Kind='REST-03-source';Path='scripts/components/rest/REST-03.ps1';Blob='ab57928f19986c707cffacb970d767ee04f5d660';Sha256='1946d8a1f3548681770d68793dde1dd40f8c60972889d12c14de84689ead67bd';Bytes=19215;LF=269},
        @{Kind='REST-03-deps';Path='scripts/components/rest/REST-03.Dependencies.ps1';Blob='0243272d4d765128c4bdbadc314a8dd6fba2934d';Sha256='6f71bfab892d89094099462df1867e3a3c7e4538e1c8d53b3a05f86e02089100';Bytes=7455;LF=81},
        @{Kind='REST-03-test';Path='tests/unit/REST-03.Tests.ps1';Blob='fad13a2d6d0de4d6af28997eb5858b910d159c71';Sha256='cc2dcdb9e021e28e3535e68ac6f3572973de044a70fce7d0646c6bdda1ff1771';Bytes=12421;LF=149},
        @{Kind='REST-03-docs';Path='docs/REST-03-encrypted-config-backup.md';Blob='eb8883e7fb7fdcd405e5c53f5472ed7ab95f7841';Sha256='83bf6fbc00a421968bc1e425e668a9d752e0a560ea29c3107f21cc35aaa9c281';Bytes=4924;LF=18}
    )
    $repoRoot=Resolve-Build01Root -Root $script:Rest04RepositoryRoot
    $canonical=Read-Rest04TrackedPin -Root $repoRoot -Pin $reportPin
    $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($canonical)) -Depth 40 -AsHashtable
    $prior=$report.actualVerifiedMetadata
    if ($report.id -cne 'REST-03' -or $report.issue -ne 173 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne '35ad951d7e75afeeb5c50e95534167a007a4ec7b' -or $report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52848907139' -or
        $report.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52848907139/job/163601291467' -or $report.artifact_id -ne 18282240501L -or
        $report.artifact_digest -cne 'sha256:86ba9fb0d97b6a6de9fa523d65004898db2e41037d0f5b86f2d72d657ef5dfa5' -or
        $prior.Id -cne 'REST-03' -or $prior.Status -cne 'PASS' -or $prior.Scope -cne 'SyntheticPrivateConfigOnly' -or
        $prior.Algorithm -cne 'AES-256-GCM' -or $prior.Kdf -cne 'PBKDF2-SHA256' -or $prior.Iterations -ne 600000 -or $prior.CiphertextBytes -ne 90 -or
        $prior.BackupRelativePath -cne 'work/config-backup-fd719085df954343a5b9b3cd8c435709.ggdpcfg' -or
        $prior.SecondBackupRelativePath -cne 'work/config-backup-69f24a21df9f4236b251d3c83383e364.ggdpcfg' -or
        $prior.CiphertextSha256 -cne '33d147b7811d0f9027e615fba26c5bfd3e5715144013bef960b121e7e23e4b18') {throw 'REST-04 prior actual encrypted synthetic proof refused.'}
    foreach ($flag in @('OutsideWindowsPartition','DistinctPhysicalPartitionVerified','SourceAclVerified','BackupAclVerified','RoundTripVerified','WrongPassphraseRefused','TamperRefused','FreshNonceSaltAndNoOverwrite','SourceUnchanged','ProtectedSentinelUnchanged','NoPlaintextBackupWritten','SeparatePassphrase','NoRemoteUpload','NoRcloneExecute')) {
        if ($prior[$flag] -isnot [bool] -or !$prior[$flag]) {throw 'REST-04 accepted prior safety proof missing.'}
    }
    foreach ($flag in @('PassphrasePersisted','RealConfigRead')) {
        if ($prior[$flag] -isnot [bool] -or $prior[$flag]) {throw 'REST-04 accepted prior safety proof mismatch.'}
    }
    foreach ($pin in $producerPins) {
        if ($report.tested_blob_shas[$pin.Path] -cne $pin.Blob) {throw 'REST-04 prior producer identity mismatch.'}
        $null=Read-Rest04TrackedPin -Root $repoRoot -Pin $pin
    }
    # Source vs final, independently read actual job logs: all semantic flags
    # match; two entirely fresh output IDs and randomized ciphertext hash.
    # This historical reference is not a runtime API call or reuse of its file.
    return [pscustomobject]@{
        ReportGitBlob=$reportPin.Blob;ReportSHA256=$reportPin.Sha256;ProducerGitBlob=$producerPins[0].Blob;ProducerDependencyGitBlob=$producerPins[1].Blob;ProducerTestGitBlob=$producerPins[2].Blob
        SourceTestedHead=$report.tested_head;SourceRunId='52848907139';SourceJobId='163601291467';SourceArtifactId='18282240501';SourceArtifactDigest=$report.artifact_digest
        FinalTestedHead='440dcad7fd0304373f23bb4c4cc6e91ca7073c35';FinalRunId='52849899689';FinalJobId='163604628221';FinalArtifactId='18280788916'
        FinalArtifactDigest='sha256:8b9aebd1150754e207d7f35fc7c70b5fede08955c02b6f58c12ead2d4452ca6a';AcceptedMerge='f68b96e561ffd0900133494185aa361d90c31a2a'
        PriorCiphertextBytes=90;PriorSourceCiphertextSha256=$prior.CiphertextSha256;PriorFinalCiphertextSha256='48f88f6ac73b27d5d35d7a75f03d75e849554c42f1cc1678f95a6090f5e392fa'
        SourceFinalSemanticMatchVerified=$true;PriorFreshOutputIds=4;PriorFileOrSecretReused=$false
    }
}
function Test-Rest04HostedScope {
    # Independent task-175 hosted review only. Never rewrite REST-03 or
    # REST-01 approval environment or branch identifiers.
    return ($IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and
        $env:RUNNER_OS -ceq 'Windows' -and $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and
        $env:GITHUB_EVENT_NAME -ceq 'pull_request' -and $env:GITHUB_BASE_REF -ceq 'main' -and $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and
        $env:GITHUB_HEAD_REF -cmatch '-175(?:-|\z)' -and [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -ceq 'X64')
}
function Test-ConfigBackupReadable {
    <#
    .SYNOPSIS
    Authenticate exact already-existing encrypted synthetic REST-03 backup,
    observe only its one approved local alias in native memory.
    .DESCRIPTION
    Input is a bounded relative name in a separate, independently scoped
    non-Windows fixed NTFS workspace and the separately supplied in-memory
    SecureString passphrase. No restore, plaintext tempfile, user config,
    external Rclone command or remote access. A correct passphrase with any
    unexpected plaintext content is refused as well as wrong passphrase.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$BackupWorkspaceRoot,[Parameter(Mandatory)][string]$BackupLabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][long]$ExpectedCiphertextBytes,[Parameter(Mandatory)][string]$ExpectedCiphertextSha256,
        [Parameter(Mandatory)][Security.SecureString]$Passphrase,[switch]$ApprovedPrivateRead,
        [ValidateRange(5,15)][int]$TimeoutSeconds=15)
    $r=[ordered]@{Id='REST-04';Status='BLOCKED';Stage='approval';Reason=$null;Dependency=$null;BackupRelativePath=$null;CiphertextBytes=$null;CiphertextSha256=$null
        Format='GGDPCFG1';Algorithm='AES-256-GCM';Kdf='PBKDF2-SHA256';Iterations=600000;OutsideWindowsPartition=$false;BackupAclVerified=$false
        CiphertextVerified=$false;AuthenticationAttempted=$false;Authenticated=$false;RemoteNames=@();NamesOnly=$true;BackupUnchanged=$false
        NoPlaintextFileWritten=$true;MemoryOnly=$true;SecureTempInterpretation='memory-only';SeparatePassphrase=$true;PassphrasePersisted=$false;NoRestore=$true;NoRcloneExecute=$true;HumanUserPassphraseEntered=$false
        NoUserConfig=$true;NoUserData=$true;NoRemoteConnection=$true;NoRemoteUpload=$true;NoSecretLog=$true;RuntimeRemoteVerified=$false}
    if (!$ApprovedPrivateRead -or !(Test-Rest04HostedScope) -or $null -eq $Passphrase -or $Passphrase.Length -lt 20 -or $Passphrase.Length -gt 256) {
        $r.Reason='Independent approved hosted task175 synthetic backup read required.';return [pscustomobject]$r
    }
    $stream=$null;$identity=$null
    try {
        $r.Stage='dependency'
        $r.Dependency=Get-Rest04AcceptedDependency
        $r.Stage='scope'
        if ($Path -cnotmatch '\Awork/config-backup-[0-9a-f]{32}\.ggdpcfg\z' -or $ExpectedCiphertextBytes -lt 61 -or $ExpectedCiphertextBytes -gt 1048636 -or
            $ExpectedCiphertextSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or !(Test-Mnt04PathSyntax -Path $BackupWorkspaceRoot) -or
            !(Test-Mnt04PathSyntax -Path $BackupLabRoot)) {throw 'REST-04 exact private backup identity required.'}
        $tempRoot=Resolve-Build01Root -Root $env:RUNNER_TEMP
        # Lexical containment before any supplied descendant metadata.
        if (!(Test-PathWithinWorkspace -Path $BackupLabRoot -WorkspaceRoot $tempRoot) -or
            [string]::Equals($tempRoot,$BackupLabRoot,[StringComparison]::OrdinalIgnoreCase) -or
            !(Test-PathWithinWorkspace -Path $BackupWorkspaceRoot -WorkspaceRoot $BackupLabRoot) -or
            [string]::Equals($BackupWorkspaceRoot,$BackupLabRoot,[StringComparison]::OrdinalIgnoreCase)) {throw 'REST-04 distinct private runner lab required.'}
        foreach ($protectedPath in $ProtectedRoots) {
            if ($protectedPath -isnot [string] -or !(Test-Mnt04PathSyntax -Path $protectedPath) -or
                !(Test-PathWithinWorkspace -Path $protectedPath -WorkspaceRoot $tempRoot)) {throw 'REST-04 protected synthetic scope refused.'}
        }
        $lab=Resolve-Build01Root -Root $BackupLabRoot
        if (![string]::Equals($lab,$BackupLabRoot,[StringComparison]::Ordinal)) {throw 'REST-04 exact private runner lab required.'}
        $root=Resolve-Build08Scope -WorkspaceRoot $BackupWorkspaceRoot -LabRoot $BackupLabRoot -ProtectedRoots $ProtectedRoots
        if (![string]::Equals($root,$BackupWorkspaceRoot,[StringComparison]::Ordinal) -or
            (Test-GgdpIsolationOverlap -First $root -Second $script:Rest04RepositoryRoot) -or
            !(Test-Rest03OutsideWindowsPartition -Path $root -TimeoutSeconds $TimeoutSeconds)) {throw 'REST-04 distinct non-Windows NTFS private workspace required.'}
        $r.OutsideWindowsPartition=$true
        $parent=Resolve-Patch02ExactChild -Parent $root -Name 'work' -Directory $true
        if (![string]::Equals($parent,[IO.Path]::Combine($root,'work'),[StringComparison]::Ordinal)) {throw 'REST-04 exact backup parent required.'}
        $leaf=$Path.Substring(5)
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        Assert-Rest03BackupAcl -Path $root -Directory $true -Identity $identity -TimeoutSeconds $TimeoutSeconds
        Assert-Rest03BackupAcl -Path $parent -Directory $true -Identity $identity -TimeoutSeconds $TimeoutSeconds
        $file=Resolve-Patch02ExactChild -Parent $parent -Name $leaf -Directory $false
        if (![string]::Equals($file,[IO.Path]::Combine($parent,$leaf),[StringComparison]::Ordinal) -or
            !(Test-PathWithinWorkspace -Path $file -WorkspaceRoot $root)) {throw 'REST-04 exact private file path refused.'}
        Assert-Rest03BackupAcl -Path $file -Directory $false -Identity $identity -TimeoutSeconds $TimeoutSeconds
        $r.BackupAclVerified=$true
        $r.Stage='ciphertext'
        $stream=Open-Build14ArtifactGuard -Path $file
        Assert-Build08SingleLinkHandle -Stream $stream
        $before=Get-Build14GuardHash -Stream $stream -ExpectedBytes $ExpectedCiphertextBytes -TimeoutSeconds $TimeoutSeconds
        if (![string]::Equals($before,$ExpectedCiphertextSha256,[StringComparison]::Ordinal)) {throw 'REST-04 ciphertext identity mismatch.'}
        $r.CiphertextVerified=$true
        $r.Stage='authenticate'
        if (!(Test-Rest04HostedScope)) {throw 'REST-04 hosted scope changed.'}
        Initialize-Rest04ReadableType
        $r.AuthenticationAttempted=$true
        $selectedName=[Ggdp.Rest04.Readable]::Authenticate($stream,$Passphrase,$TimeoutSeconds*1000)
        if (![string]::Equals($selectedName,'rest03-fixture:',[StringComparison]::Ordinal)) {throw 'REST-04 unknown name refused.'}
        $r.Stage='post-integrity'
        $after=Get-Build14GuardHash -Stream $stream -ExpectedBytes $ExpectedCiphertextBytes -TimeoutSeconds $TimeoutSeconds
        if (![string]::Equals($before,$after,[StringComparison]::Ordinal)) {throw 'REST-04 encrypted backup changed.'}
        Assert-Build08SingleLinkHandle -Stream $stream
        if (!(Test-Rest03OutsideWindowsPartition -Path $root -TimeoutSeconds $TimeoutSeconds)) {throw 'REST-04 external partition changed.'}
        Assert-Rest03BackupAcl -Path $file -Directory $false -Identity $identity -TimeoutSeconds $TimeoutSeconds
        Assert-Rest03BackupAcl -Path $parent -Directory $true -Identity $identity -TimeoutSeconds $TimeoutSeconds
        $r.BackupUnchanged=$true;$r.Authenticated=$true;$r.RemoteNames=[string[]]@($selectedName)
        $r.BackupRelativePath=$Path;$r.CiphertextBytes=$ExpectedCiphertextBytes;$r.CiphertextSha256=$before
        $r.Status='PASS';$r.Stage='complete'
    } catch {
        if ($r.AuthenticationAttempted) {$r.Status='FAIL'}
        $r.Reason='Encrypted synthetic backup read refused at '+$r.Stage+'; no names or config content exposed.'
        $r.RemoteNames=@();$r.Authenticated=$false
    } finally {
        if ($null -ne $stream) {$stream.Dispose()}
        if ($null -ne $identity) {$identity.Dispose()}
    }
    return [pscustomobject]$r
}
