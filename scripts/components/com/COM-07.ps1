#requires -Version 7.2
# Read small JSON documents, not unbounded data streams. Errors never echo the payload.
function Read-JsonFile {
    [CmdletBinding()]
    param([Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Path)

    $stream = $null
    $doc = $null
    try {
        $item = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($item -isnot [IO.FileInfo]) { throw 'Not a file' }
        $stream = [IO.File]::Open($item.FullName, 'Open', 'Read', 'Read')
        if ($stream.Length -gt 16MB) { throw 'File exceeds 16 MiB' }
        $bytes = [byte[]]::new([int]$stream.Length)
        $pos = 0
        while ($pos -lt $bytes.Length) {
            $n = $stream.Read($bytes, $pos, $bytes.Length - $pos)
            if ($n -eq 0) { throw 'Unexpected EOF' }
            $pos += $n
        }
        $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes)
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        # Reject malformed input before ConvertFrom-Json's more permissive parser runs.
        $opts = [System.Text.Json.JsonDocumentOptions]::new()
        $opts.MaxDepth = 100
        $doc = [System.Text.Json.JsonDocument]::Parse([string]$text, $opts)
        $params = @{ InputObject=$text; Depth=100; NoEnumerate=$true; AsHashtable=$true; ErrorAction='Stop' }
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind = 'String' }
        $value = ConvertFrom-Json @params
        return ,$value
    } catch {
        throw [IO.InvalidDataException]::new("Could not read valid UTF-8 JSON from '$Path'.")
    } finally {
        if ($null -ne $doc) { $doc.Dispose() }
        if ($null -ne $stream) { $stream.Dispose() }
    }
}
