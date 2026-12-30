# Read only the Go package clause. The rest of the file is not evaluated.
function Read-GoPackageDeclaration {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Path)

    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item -isnot [System.IO.FileInfo]) { throw 'Expected a regular Go source file.' }
    # Registry files are small. Read at most the cap plus one byte even if the file grows.
    $cap = 4 * 1024 * 1024
    if ($item.Length -gt $cap) { throw 'Go source exceeds 4 MiB.' }
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($item.FullName))
    try { $bytes = $reader.ReadBytes($cap + 1) } finally { $reader.Dispose() }
    if ($bytes.Length -gt $cap) { throw 'Go source exceeds 4 MiB.' }
    $text = [Text.UTF8Encoding]::new($false,$true).GetString($bytes)

    # The Go scanner treats a line comment (or a block comment containing LF)
    # as a newline. CR alone is whitespace, not an inserted semicolon.
    function Skip-GoTrivia([int]$index) {
        $hadLF = $false
        while ($index -lt $text.Length) {
            $ch = $text[$index]
            if ($ch -eq [char]10) { $hadLF = $true; $index++; continue }
            if ($ch -in @([char]32,[char]9,[char]13)) { $index++; continue }
            if ($ch -ne '/' -or $index + 1 -ge $text.Length) { break }
            switch ($text[$index+1]) {
                '/' {
                    $end = $text.IndexOf([char]10, $index+2)
                    if ($end -lt 0) { $index = $text.Length } else { $index = $end+1; $hadLF = $true }
                }
                '*' {
                    $end = $text.IndexOf('*/', $index+2, [StringComparison]::Ordinal)
                    if ($end -lt 0) { throw 'Unterminated block comment in package clause.' }
                    if ($text.IndexOf([char]10, $index+2, $end-$index-2) -ge 0) { $hadLF = $true }
                    $index = $end + 2
                }
                default { return [pscustomobject]@{ Offset=$index; Newline=$hadLF } }
            }
        }
        return [pscustomobject]@{ Offset=$index; Newline=$hadLF }
    }

    $i = 0
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $i = 1 }
    $i = (Skip-GoTrivia $i).Offset
    if ($i+7 -gt $text.Length -or [string]::CompareOrdinal($text,$i,'package',0,7) -ne 0) {
        throw 'Expected package as the first Go token.'
    }
    $start = (Skip-GoTrivia ($i+7)).Offset
    if ($start -eq $i+7) { throw 'Expected separator after package keyword.' }

    $i = $start
    # Use Unicode scalar categories (not UTF-16 code unit regexes). Go permits
    # letters, the underscore, and decimal digits except as the first character.
    $letter = @('UppercaseLetter','LowercaseLetter','TitlecaseLetter','ModifierLetter','OtherLetter')
    while ($i -lt $text.Length) {
        $category = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($text,$i).ToString()
        if ($text[$i] -ne '_' -and $category -notin $letter -and ($category -ne 'DecimalDigitNumber' -or $i -eq $start)) { break }
        if ([char]::IsHighSurrogate($text[$i])) { $i += 2 } else { $i++ }
    }
    if ($i -eq $start) { throw 'Missing or invalid package name.' }
    $name = $text.Substring($start, $i-$start)
    $keywords = 'break default func interface select case defer go map struct chan else goto package switch const fallthrough if range type continue for import return var'.Split(' ')
    if ($name -ceq '_' -or $name -cin $keywords) { throw 'Invalid Go package identifier.' }

    $tail = Skip-GoTrivia $i
    if (-not $tail.Newline -and $tail.Offset -lt $text.Length -and $text[$tail.Offset] -ne ';') {
        throw 'Expected semicolon or newline after Go package name.'
    }
    return $name
}
