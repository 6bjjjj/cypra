# Installs Cypra for the current user on Windows (x86-64). No administrator rights.
#
#   irm https://raw.githubusercontent.com/6bjjjj/cypra/main/install.ps1 | iex
#
# The same line updates it. To uninstall:
#
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/6bjjjj/cypra/main/install.ps1))) -Uninstall
#
# Every switch has an environment variable, for the first form: CYPRA_INSTALL_DIR, CYPRA_UNINSTALL=1, CYPRA_NO_PATH=1, CYPRA_NO_VSCODE=1.
param(
    [string]$Dir = $env:CYPRA_INSTALL_DIR,                  # where the program goes; without it %LOCALAPPDATA%\Programs\Cypra
    [string]$Base = $env:CYPRA_BASE,                        # where the files of the release are: an https address or a folder
    [switch]$Uninstall = [bool]$env:CYPRA_UNINSTALL,
    [switch]$NoPath = [bool]$env:CYPRA_NO_PATH,             # leave the PATH of the user as it is
    [switch]$NoVSCode = [bool]$env:CYPRA_NO_VSCODE
)

$cypraFailed = & {
    $ErrorActionPreference = 'Stop'
    $page = 'https://github.com/6bjjjj/cypra'
    $winget = 'winget install --exact --id BrechtSanders.WinLibs.POSIX.UCRT'
    $extension = 'cypra.cypra'

    function Say($text) { Write-Host $text }
    function Warn($text) { Write-Host $text -ForegroundColor Yellow }

    # Runs a program and gives back its status and all of its output. (With 'Stop', Windows PowerShell 5.1 takes a line on stderr for a failure.)
    function Run($program, [string[]]$with) {
        $ErrorActionPreference = 'Continue'
        $lines = & $program @with 2>&1 | ForEach-Object { "$_" }
        [pscustomobject]@{ Status = $LASTEXITCODE; Text = ($lines -join "`n").Trim() }
    }

    function Ask($question) {
        try {
            if ([Console]::IsInputRedirected) { return $false }
            (Read-Host "$question [Y/n]") -match '^\s*(y.*)?$'
        } catch { $false }                                  # nobody is there to answer
    }

    # ---------------------------------------------------------------- files of the release

    function Get-ReleaseFile($name, $folder) {
        $to = Join-Path $folder $name
        try {
            if (Test-Path -LiteralPath $Base -PathType Container) { Copy-Item -LiteralPath (Join-Path $Base $name) -Destination $to }
            else {
                $web = New-Object Net.WebClient
                if ($web.Proxy) { $web.Proxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials }
                $web.DownloadFile("$Base/$name", $to)
            }
        } catch { throw "Cannot get $name from ${Base}: $($_.Exception.GetBaseException().Message)`nIs this computer online? The files of the release are at $page/releases" }
        $to
    }

    function Get-Sum($file) {
        $sha = [Security.Cryptography.SHA256]::Create(); $s = [IO.File]::OpenRead($file)
        try { [BitConverter]::ToString($sha.ComputeHash($s)).Replace('-', '').ToLowerInvariant() } finally { $s.Dispose(); $sha.Dispose() }
    }

    # The file, but only when it is the one that the release lists
    function Get-CheckedFile($name, $folder, $sums) {
        $want = $null
        foreach ($l in [IO.File]::ReadAllLines($sums)) { if ($l -match '^([0-9a-fA-F]{64}) [ *](.+)$' -and $Matches[2] -eq $name) { $want = $Matches[1].ToLowerInvariant() } }
        if (-not $want) { throw "SHA256SUMS of the release does not name $name" }
        $file = Get-ReleaseFile $name $folder
        $got = Get-Sum $file
        if ($got -ne $want) { throw "$name is damaged or was changed: its SHA-256 is $got, the release says $want. Nothing was installed from it." }
        $file
    }

    # ---------------------------------------------------------------- PATH

    function Test-SameFolder($a, $b) {
        $x, $y = @($a, $b | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).Trim().Trim('"').TrimEnd('\') })
        $x -eq $y
    }
    function Add-Folder($list, $folder) {
        foreach ($p in $list -split ';') { if ($p -and (Test-SameFolder $p $folder)) { return $list } }
        if ($list) { $list.TrimEnd(';') + ';' + $folder } else { $folder }
    }
    function Remove-Folder($list, $folder) {
        (@($list -split ';') | Where-Object { -not ($_ -and (Test-SameFolder $_ $folder)) }) -join ';'
    }
    # The PATH of the user as it is written in the registry: names such as %USERPROFILE% in it have to stay names
    function Read-Path($key) { [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames') }
    function Write-Path($key, $list) {
        $kind = if ($key.GetValueNames() -contains 'Path') { $key.GetValueKind('Path') } else { 'ExpandString' }
        $key.SetValue('Path', $list, $kind)
    }
    function Edit-UserPath($edit) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
        try {
            $old = Read-Path $key
            $new = & $edit $old $Dir
            if ($new -eq $old) { return $false }
            Write-Path $key $new
        } finally { $key.Dispose() }
        # setting any variable through .NET tells the running programs that the environment has changed
        $name = 'CYPRA_' + [Guid]::NewGuid().ToString('N')
        [Environment]::SetEnvironmentVariable($name, '1', 'User'); [Environment]::SetEnvironmentVariable($name, $null, 'User')
        $true
    }
    # What an installer has just added to the PATH, for this window, too
    function Update-SessionPath {
        foreach ($where in 'Machine', 'User') { foreach ($p in [string][Environment]::GetEnvironmentVariable('Path', $where) -split ';') { if ($p) { $env:Path = Add-Folder $env:Path $p } } }
    }

    # ---------------------------------------------------------------- GCC and VS Code

    # GCC for 64 bits in the PATH, as the first line of its version; nothing when there is none
    function Find-Gcc {
        if ($env:CYPRA_CC) { return "CYPRA_CC = $env:CYPRA_CC" }
        $gcc = Get-Command gcc -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $gcc) { return }
        $machine = Run $gcc.Source '-dumpmachine'; $version = Run $gcc.Source '--version'
        if ($machine.Status -ne 0 -or $machine.Text -notmatch '^x86_64' -or $version.Text -match 'clang') { Warn "  $($gcc.Source) cannot be used: Cypra needs GCC for x86-64."; return }
        "$(($version.Text -split "`n")[0]) ($($gcc.Source))"
    }

    function Find-Code {
        $c = Get-Command code -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c) { return $c.Source }
        foreach ($d in "$env:LOCALAPPDATA\Programs", $env:ProgramFiles) { $p = Join-Path $d 'Microsoft VS Code\bin\code.cmd'; if (Test-Path -LiteralPath $p) { return $p } }
    }

    # ---------------------------------------------------------------- the two jobs

    function Remove-Old {                                   # programs of earlier versions that were still running at the update
        Get-ChildItem -LiteralPath $Dir -Filter 'cypra-old-*.exe' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    # A running program cannot be overwritten or deleted, but renamed: VS Code keeps `cypra lsp` running
    function Move-Away($exe) { if (Test-Path -LiteralPath $exe) { $old = Join-Path $Dir "cypra-old-$([Guid]::NewGuid().ToString('N')).exe"; Move-Item -LiteralPath $exe -Destination $old; $old } }

    function Install-Cypra {
        $machine = [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Environment', 'PROCESSOR_ARCHITECTURE', $env:PROCESSOR_ARCHITECTURE)
        if ($machine -ne 'AMD64') { throw "This is a Windows for $machine. Cypra runs on 64-bit Windows for Intel and AMD processors (x86-64) only." }
        $exe = Join-Path $Dir 'cypra.exe'
        Say 'Installing Cypra for you. No administrator rights are needed.'
        Say "  program  $exe"
        if (-not $NoPath) { Say '  PATH     this folder is added to your PATH' }
        Say '  GCC      Cypra needs it to compile programs. If it is missing, you are asked.'
        if (-not $NoVSCode) { Say '  VS Code  gets the Cypra extension, if VS Code is there' }
        Say ''
        $temp = Join-Path ([IO.Path]::GetTempPath()) ('cypra-' + [Guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $temp)
        try {
            Say 'Downloading ...'
            $sums = Get-ReleaseFile 'SHA256SUMS' $temp
            $zip = Get-CheckedFile 'cypra-windows-x86_64.zip' $temp $sums
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $new = Join-Path $temp 'new'; [IO.Compression.ZipFile]::ExtractToDirectory($zip, $new)
            $v = Run (Join-Path $new 'cypra.exe') 'version'
            if ($v.Status -ne 0) { throw "The downloaded program does not start here (status $($v.Status)). $($v.Text)" }

            [void](New-Item -ItemType Directory -Force -Path $Dir)
            $old = Move-Away $exe
            try { Copy-Item -LiteralPath (Join-Path $new 'cypra.exe') -Destination $exe }
            catch { if ($old) { Move-Item -LiteralPath $old -Destination $exe -Force }; throw }
            foreach ($f in 'LICENSE', 'NOTICE') { Copy-Item -LiteralPath (Join-Path $new $f) -Destination (Join-Path $Dir "$f.txt") -Force }
            Remove-Old
            Say "  $($v.Text) is in $Dir"

            if (-not $NoPath -and (Edit-UserPath ${function:Add-Folder})) { Say '  added to your PATH' }
            $env:Path = Add-Folder $env:Path $Dir
            $first = Get-Command cypra -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($first -and $first.Source -ne $exe) { Warn "  Another cypra comes first in your PATH: $($first.Source)" }

            $gcc = Find-Gcc
            if (-not $gcc) {
                Say ''
                Say 'GCC is missing. WinLibs is a free build of it for Windows; it needs about 1 GB on the disk.'
                if (-not (Get-Command winget -CommandType Application -ErrorAction SilentlyContinue)) { Warn '  winget is not there. Get GCC from https://winlibs.com and add its folder mingw64\bin to your PATH.' }
                elseif (Ask "Install it now with '$winget'?") {
                    & winget install --exact --id BrechtSanders.WinLibs.POSIX.UCRT | Out-Host
                    Update-SessionPath; $gcc = Find-Gcc
                    if (-not $gcc) { Warn '  GCC is still not in the PATH.' }
                }
            }
            if ($gcc) {
                Say "  GCC: $gcc"
                Say 'Preparing the runtime and compiling a first program (once, up to a minute) ...'
                $p = Run $exe 'prepare'
                if ($p.Status -ne 0) { throw "Cypra is installed, but this GCC cannot build its runtime. It is tested with GCC 16: $winget`n$($p.Text)" }
                $hello = Join-Path $temp 'hello.cyp'; [IO.File]::WriteAllText($hello, "print(`"Hello from Cypra`", sum(i * i for i in range(10)))`n")
                $h = Run $exe @('run', $hello)
                if ($h.Status -ne 0 -or $h.Text -ne 'Hello from Cypra 285') { throw "Cypra is installed, but the first program failed (status $($h.Status)):`n$($h.Text)" }
                Say "  it printed: $($h.Text)"
            }

            if (-not $NoVSCode) {
                $code = Find-Code
                if (-not $code) { Say "VS Code was not found. For later: run this script again, or install cypra-vscode.vsix from $page/releases" }
                else {
                    try {
                        $r = Run $code @('--install-extension', (Get-CheckedFile 'cypra-vscode.vsix' $temp $sums), '--force')
                        if ($r.Status -ne 0) { throw $r.Text }
                        Say 'The Cypra extension is in VS Code. If VS Code is open, restart it.'
                    } catch { Warn "The extension was not installed in VS Code: $($_.Exception.Message)" }
                }
            }
        } finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }

        Say ''
        if ($gcc) { Say 'Done. Write a program into hello.cyp, then: cypra run hello.cyp' }
        else { Warn "Cypra is installed, but it cannot compile programs before GCC is there:`n  $winget`nThen open a new terminal and try: cypra prepare" }
        if (-not $NoPath) { Say 'Terminals that were open before do not know the new PATH: open a new one.' }
        else { Say "Your PATH was not changed: $Dir" }
        Say "Learn Cypra: $page/blob/main/docs/TUTORIAL.md"
    }

    function Uninstall-Cypra {
        Say "Uninstalling Cypra from $Dir"
        $exe = Join-Path $Dir 'cypra.exe'
        if (Test-Path -LiteralPath $exe) { [void](Move-Away $exe); Say '  the program is gone' } else { Say '  there is no cypra.exe' }
        Remove-Old
        foreach ($f in 'LICENSE.txt', 'NOTICE.txt') { Remove-Item -LiteralPath (Join-Path $Dir $f) -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $Dir) {
            $left = @(Get-ChildItem -LiteralPath $Dir -Force)
            if (-not $left) { Remove-Item -LiteralPath $Dir -Force }
            elseif ($left | Where-Object { $_.Name -like 'cypra-old-*.exe' }) { Warn "  The old program is still running (VS Code?). Close it, then delete $Dir" }
            else { Say "  other files are left in $Dir" }
        }
        if (-not $NoPath -and (Edit-UserPath ${function:Remove-Folder})) { Say '  removed from your PATH' }
        $env:Path = Remove-Folder $env:Path $Dir
        if (-not $env:CYPRA_CACHE) {                        # only what the compiler keeps there itself
            $parent = Join-Path $env:USERPROFILE '.cypra'; $cache = Join-Path $parent 'cache'
            if (Test-Path -LiteralPath $cache) { Remove-Item -LiteralPath $cache -Recurse -Force -ErrorAction SilentlyContinue; Say "  removed the cache $cache" }
            if ((Test-Path -LiteralPath $parent) -and -not (Get-ChildItem -LiteralPath $parent -Force)) { Remove-Item -LiteralPath $parent -Force }
        }
        if (-not $NoVSCode -and ($code = Find-Code)) { if ((Run $code @('--uninstall-extension', $extension)).Status -eq 0) { Say '  removed the extension from VS Code' } }
        Say 'Done. GCC and your own programs were not touched.'
    }

    try {
        Remove-Item Env:CYPRA_UNINSTALL -ErrorAction SilentlyContinue      # or the next installation in this window would uninstall
        if (-not $Dir) { $Dir = Join-Path $env:LOCALAPPDATA 'Programs\Cypra' }
        $Dir = [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Location -PSProvider FileSystem).ProviderPath, $Dir)).TrimEnd('\')
        if (-not $Base) { $Base = "$page/releases/latest/download" }
        $Base = $Base.TrimEnd('/')
        if ($Base -match '^http:' -and $Base -notmatch '^http://(127\.0\.0\.1|localhost)(:\d+)?(/|$)') { throw "The address must begin with https: $Base" }
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        if ($Uninstall) { Uninstall-Cypra | Out-Null } else { Install-Cypra | Out-Null }
        $false
    } catch {
        Write-Host "`nCypra: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "Questions and faults: $page/issues"
        $true
    }
}
if ($cypraFailed -and $PSCommandPath) { exit 1 }            # in `irm ... | iex` an exit would close the window
