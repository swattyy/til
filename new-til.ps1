<#
.SYNOPSIS
    Start a TIL note, or publish finished notes (rebuild the index, commit, push).

.DESCRIPTION
    -Category and -Title write <category>/<slug>.md from the note template
    and open it.

    -Publish rebuilds README.md from the notes, stages README.md and the
    changed notes (nothing else), lists what it is about to commit, commits,
    and pushes. It refuses to run if any other file has changed, so stray
    files never reach the public repo, and it stops at the first git step
    that fails.

.EXAMPLE
    ./new-til.ps1 -Category powershell -Title "Splatting hashtables into cmdlets"
    # writes powershell/splatting-hashtables-into-cmdlets.md from the template and opens it

.EXAMPLE
    ./new-til.ps1 -Publish
    # rebuilds README.md, commits new and changed notes, and pushes
#>
[CmdletBinding(DefaultParameterSetName = 'New')]
param(
    [Parameter(Mandatory, ParameterSetName = 'New')][string]$Category,
    [Parameter(Mandatory, ParameterSetName = 'New')][string]$Title,
    [Parameter(ParameterSetName = 'New')][switch]$NoOpen,
    [Parameter(Mandatory, ParameterSetName = 'Publish')][switch]$Publish
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
# UTF-8 without a BOM. Windows PowerShell 5.1 would otherwise read and write
# text in the ANSI code page and garble anything that isn't ASCII.
$utf8 = New-Object System.Text.UTF8Encoding $false

function Write-Utf8File([string]$Path, [string[]]$Lines) {
    # LF line endings, matching .gitattributes, in PowerShell 5.1 and 7 alike.
    [IO.File]::WriteAllText($Path, (($Lines -join "`n") + "`n"), $utf8)
}

function Get-Slug([string]$Text) {
    # Accents and apostrophes are dropped ("Don't" -> "dont", an accented e
    # -> "e"), and every other run of non-alphanumerics becomes one hyphen.
    $plain = $Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
    $plain = $plain -replace '[''\u2018\u2019]', ''
    ($plain.ToLowerInvariant() -creplace '[^a-z0-9]+', '-').Trim('-')
}

function Get-NoteFile {
    # Notes live one level down, as <category>/<note>.md. Names that start
    # with a dot (.git, .github, ...) are skipped. Only names below the repo
    # root are checked, so a dot folder above the repo changes nothing.
    $files = @(Get-ChildItem -LiteralPath $root -Directory |
        Where-Object { $_.Name -notlike '.*' } |
        ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -File } |
        Where-Object { $_.Extension -eq '.md' -and $_.Name -notlike '.*' })
    # Sort ordinally so the index comes out the same in PowerShell 5.1 and 7.
    $keys = [string[]]@($files | ForEach-Object { $_.Directory.Name + [char]0 + $_.Name })
    [Array]::Sort($keys, $files, [StringComparer]::Ordinal)
    $files
}

function Get-NoteTitle([string]$Path) {
    # A note's title is its first line, "# <title>". Read it as UTF-8: in
    # 5.1, Get-Content would assume the ANSI code page for a file with no BOM.
    $first = [IO.File]::ReadAllLines($Path, $utf8) | Where-Object { $_.Trim() } | Select-Object -First 1
    if ($first -match '^#\s+(.+?)\s*$') { $Matches[1] } else { [IO.Path]::GetFileNameWithoutExtension($Path) }
}

function Format-NoteCount([int]$Count) {
    if ($Count -eq 1) { '1 note' } else { "$Count notes" }
}

function Write-Index {
    $notes = @(Get-NoteFile)
    $count = if ($notes.Count -eq 0) { 'No notes yet.' } else { (Format-NoteCount $notes.Count) + '.' }
    $lines = @(
        '# TIL'
        ''
        'Short notes on things I learn doing IT and security work. One idea per note, written so I can use it again in under a minute.'
        ''
        "**$count** New ones start with ``./new-til.ps1 -Category <topic> -Title ""<title>""`` and go up with ``./new-til.ps1 -Publish``."
    )
    $current = $null
    foreach ($note in $notes) {
        $category = $note.Directory.Name
        if ($category -ne $current) {
            $lines += @('', "## $category", '')
            $current = $category
        }
        $text = (Get-NoteTitle $note.FullName) -replace '([\\\[\]])', '\$1'
        $href = [Uri]::EscapeDataString($category) + '/' + [Uri]::EscapeDataString($note.Name)
        $lines += "- [$text]($href)"
    }
    Write-Utf8File (Join-Path $root 'README.md') $lines
}

function Invoke-Git([string[]]$GitArgs) {
    # Run git in the repo and throw if it fails, so no later step runs.
    $out = @(& git -C $root @GitArgs)
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $LASTEXITCODE." }
    $out
}

function Send-Branch([string[]]$PushArgs) {
    & git -C $root @PushArgs
    if ($LASTEXITCODE -ne 0) {
        throw "git $($PushArgs -join ' ') failed with exit code $LASTEXITCODE. Anything already committed is still local; fix the problem and run ./new-til.ps1 -Publish again to push it."
    }
}

function Test-NotePath([string]$Path) {
    # README.md, or <category>/<note>.md with no dot-names (git quotes unusual
    # paths, and a quoted path never matches, so it is treated as not a note).
    $Path -ceq 'README.md' -or $Path -match '^[^./"][^/]*/[^./][^/]*\.md$'
}

if (-not $Publish) {
    $Title = ($Title -replace '\s+', ' ').Trim()
    if (-not $Title) { throw 'The title is blank.' }
    $folder = Get-Slug $Category
    if (-not $folder) { throw "The category '$Category' has no letters or digits to name a folder with." }
    $dir = Join-Path $root $folder

    $slug = Get-Slug $Title
    if (-not $slug) {
        # Nothing in the title to build a file name from (say, "???"): use the date.
        $base = 'note-' + (Get-Date -Format 'yyyy-MM-dd')
        $slug = $base
        $i = 2
        while (Test-Path -LiteralPath (Join-Path $dir "$slug.md")) { $slug = "$base-$i"; $i++ }
    }
    $file = Join-Path $dir "$slug.md"
    if (Test-Path -LiteralPath $file) { throw "Note already exists: $file" }

    [IO.Directory]::CreateDirectory($dir) | Out-Null
    $today = Get-Date -Format 'yyyy-MM-dd'
    Write-Utf8File $file @(
        "# $Title"
        ''
        "_$($today)_"
        ''
        '**Problem:** '
        ''
        '**Fix:**'
        ''
        '```'
        ''
        '```'
        ''
        '**Why it works:** '
    )
    Write-Output "Created $folder/$slug.md"
    if (-not $NoOpen) { Invoke-Item -LiteralPath $file }
    return
}

# -Publish. Check everything before changing anything.
$branch = $null
$upstream = $null
$ahead = 0
$toStage = @()
$blocked = @()
foreach ($line in (Invoke-Git @('status', '--porcelain=v2', '--branch', '--untracked-files=all'))) {
    if ($line -match '^# branch\.head (.+)$') { $branch = $Matches[1]; continue }
    if ($line -match '^# branch\.upstream (.+)$') { $upstream = $Matches[1]; continue }
    if ($line -match '^# branch\.ab \+(\d+) -\d+$') { $ahead = [int]$Matches[1]; continue }
    if ($line -like '#*') { continue }

    # Porcelain v2: "1 XY ... path" (changed), "2 XY ... path<TAB>orig"
    # (renamed), "? path" (untracked). Anything else (an unmerged "u" entry)
    # is never a plain note change.
    $kind = $line.Substring(0, 1)
    if ($kind -eq '?') {
        $paths = @($line.Substring(2)); $xy = '??'
    } elseif ($kind -eq '1') {
        $paths = @(($line -split ' ', 9)[8]); $xy = $line.Substring(2, 2)
    } elseif ($kind -eq '2') {
        $paths = @(($line -split ' ', 10)[9] -split "`t"); $xy = $line.Substring(2, 2)
    } else {
        $blocked += $line; continue
    }
    $shown = '{0} {1}' -f $xy.Replace('.', ' '), ($paths -join ' <- ')
    if (@($paths | Where-Object { -not (Test-NotePath $_) }).Count) { $blocked += $shown; continue }
    # Stage what has unstaged changes (Y is not "."); a staged rename's old
    # path is already gone from the index and the disk, so only the new one.
    if ($xy[1] -ne '.' -and $paths[0] -cne 'README.md') { $toStage += $paths[0] }
}

if (-not $branch -or $branch -eq '(detached)') { throw 'HEAD is detached. Check out a branch before publishing.' }
if ($blocked) {
    Write-Output 'These changes are not notes, so -Publish will not commit them:'
    $blocked | ForEach-Object { Write-Output "  $_" }
    throw 'Refusing to publish. Commit, stash, or remove the changes above (or add them to .gitignore), then run -Publish again.'
}
if ($upstream) {
    $pushArgs = @('push')
} elseif (@(Invoke-Git @('remote')) -contains 'origin') {
    $pushArgs = @('push', '--set-upstream', 'origin', $branch)
} else {
    throw "Branch '$branch' has no upstream and there is no 'origin' remote. Add one first: git remote add origin <url>"
}

Write-Index
Invoke-Git (@('add', '--', 'README.md') + $toStage) | Out-Null
$staged = @(Invoke-Git @('diff', '--cached', '--name-status'))
if (-not $staged) {
    if (-not $upstream -or $ahead -gt 0) {
        Write-Output "Nothing new to commit. Pushing $branch."
        Send-Branch $pushArgs
    } else {
        Write-Output 'Nothing to publish.'
    }
    return
}

$added = @(); $updated = @(); $removed = @()
foreach ($entry in $staged) {
    $fields = $entry -split "`t"
    $path = $fields[-1]
    if ($path -ceq 'README.md') { continue }
    switch ($fields[0].Substring(0, 1)) {
        'A' { $added += $path }
        'D' { $removed += $path }
        default { $updated += $path }   # M, or R/T: renamed or retyped
    }
}
$titleOf = @{}
foreach ($path in $added + $updated) { $titleOf[$path] = Get-NoteTitle (Join-Path $root $path) }

$total = $added.Count + $updated.Count + $removed.Count
$body = @()
if ($total -eq 0) {
    $subject = 'TIL: rebuild the index'
} elseif ($total -eq 1) {
    if ($added) { $subject = 'TIL: ' + $titleOf[$added[0]] }
    elseif ($updated) { $subject = 'TIL: update ' + $titleOf[$updated[0]] }
    else { $subject = 'TIL: remove ' + $removed[0] }   # the file is gone; name it by path
} else {
    $parts = @()
    if ($added) { $parts += 'add ' + (Format-NoteCount $added.Count) }
    if ($updated) { $parts += 'update ' + (Format-NoteCount $updated.Count) }
    if ($removed) { $parts += 'remove ' + (Format-NoteCount $removed.Count) }
    $subject = 'TIL: ' + ($parts -join ', ')
    foreach ($path in $added) { $body += '- Add: {0} ({1})' -f $titleOf[$path], $path }
    foreach ($path in $updated) { $body += '- Update: {0} ({1})' -f $titleOf[$path], $path }
    foreach ($path in $removed) { $body += '- Remove: {0}' -f $path }
}
if ($subject.Length -gt 72) {
    # Keep the subject line short; the full text goes in the body.
    if (-not $body) { $body = @($subject) }
    $subject = $subject.Substring(0, 69).TrimEnd() + '...'
}

Write-Output "Committing to ${branch}:"
foreach ($entry in $staged) {
    $fields = $entry -split "`t"
    Write-Output ('  {0,-5} {1}' -f $fields[0], ($fields[1..($fields.Count - 1)] -join ' -> '))
}
Write-Output "  message: $subject"

# The message goes through a file: Windows PowerShell 5.1 mangles double
# quotes inside native-command arguments, and titles can contain them.
$messageFile = [IO.Path]::GetTempFileName()
try {
    $message = $subject
    if ($body) { $message += "`n`n" + ($body -join "`n") }
    [IO.File]::WriteAllText($messageFile, $message + "`n", $utf8)
    Invoke-Git @('commit', '--quiet', '--file', $messageFile) | Out-Null
} finally {
    Remove-Item -LiteralPath $messageFile -Force -ErrorAction SilentlyContinue
}
Write-Output ('Committed {0}. Pushing {1}.' -f (Invoke-Git @('rev-parse', '--short', 'HEAD')), $branch)
Send-Branch $pushArgs
