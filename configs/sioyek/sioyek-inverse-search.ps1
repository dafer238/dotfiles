# Windows counterpart of sioyek-inverse-search: open FILE at LINE in the most
# recently started nvim. nvim on Windows listens on \\.\pipe\nvim.<pid>.<n>.
# sioyek runs it via inverse_search_command (setup_sioyek.ps1 writes that line).
param(
    [Parameter(Mandatory = $true)][string]$File,
    [Parameter(Mandatory = $true)][string]$Line
)

$server = Get-ChildItem -LiteralPath '\\.\pipe\' -ErrorAction SilentlyContinue |
    ForEach-Object {
        if ($_.Name -notmatch '^nvim\.(\d+)\.\d+$') { return }
        $proc = Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue
        if ($proc) { [pscustomobject]@{ Pipe = '\\.\pipe\' + $_.Name; Start = $proc.StartTime } }
    } |
    Sort-Object Start -Descending |
    Select-Object -First 1

if (-not $server) { exit 1 }

# The path goes inside a Vim single-quoted string ('' escapes '), and
# --remote-send reads <...> as key notation, so a literal < becomes <lt>.
$path = $File.Replace("'", "''").Replace('<', '<lt>')
$lineNr = [int]$Line

& nvim --server $server.Pipe --remote-send ":execute 'edit' fnameescape('$path')<CR>:$lineNr<CR>"
