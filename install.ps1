# uncensored-ai installer for Windows (PowerShell 5.1 or newer).
#
#   powershell -ExecutionPolicy Bypass -File install.ps1
#
# If you saved this file instead, run it with:
#   powershell -ExecutionPolicy ByPass -File install.ps1
#
# What it does (safe to run again, it only updates what it made):
#   1. Makes sure Python 3.9 or newer exists. If not, it installs uv with the
#      official installer from astral.sh and runs `uv python install 3.12`.
#   2. Puts the app in %USERPROFILE%\.uncensored-ai\app (git clone or pull if
#      git exists, otherwise it downloads the main branch zip from GitHub).
#   3. Creates %USERPROFILE%\.uncensored-ai\bin\uai.cmd and adds that folder to
#      your USER PATH (no admin rights needed).
#   4. Starts `uai`.
#
# It never asks for admin rights. Your models, settings and other files are not touched.
#
# Optional environment variables:
#   UAI_NO_RUN=1          do everything except starting uai at the end
#   UAI_MODEL=<id>        then install this model from the list (uai install <id>) instead of the setup
#   UAI_HOME=C:\some\dir  use another folder instead of %USERPROFILE%\.uncensored-ai
#   UAI_REPO_URL, UAI_ZIP_URL   use a fork or mirror instead of the configured repo
#   UAI_BRANCH              branch to install (default: auditoria-seguridad)

& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is very slow with the progress bar in PowerShell 5.1

    $RepoUrl = 'https://github.com/corre00/corre-uncensored-ai.git'
    if ($env:UAI_REPO_URL) { $RepoUrl = $env:UAI_REPO_URL }
    $UaiBranch = 'auditoria-seguridad'
    if ($env:UAI_BRANCH) { $UaiBranch = $env:UAI_BRANCH }
    $ZipUrl = "https://github.com/corre00/corre-uncensored-ai/archive/refs/heads/$UaiBranch.zip"
    if ($env:UAI_ZIP_URL) { $ZipUrl = $env:UAI_ZIP_URL }
    $UvInstallCommand = 'irm https://astral.sh/uv/install.ps1 | iex'
    $UnixCommand = 'bash ./install.sh'

    # Shared state lives in these objects, not in script-scope variables: under
    # irm | iex the script scope is the global scope of the person's window.
    $Done = New-Object System.Collections.Generic.List[string]
    $State = @{ GitExe = $null; UseColor = (-not $env:NO_COLOR) }

    function Write-Line([string]$Text, [string]$Color) {
        if ($State.UseColor -and $Color) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
    }
    function Write-Step([string]$Text) { Write-Host ''; Write-Line "==> $Text" 'Cyan' }
    function Write-Ok([string]$Text) { Write-Line "  ok  $Text" 'Green' }
    function Write-Warn([string]$Text) { Write-Line "  warning  $Text" 'Yellow' }
    function Add-Done([string]$Text) { $Done.Add("  - $Text") }

    # Show paths under the user folder as ~\...
    function Format-Path([string]$Path) {
        $userHome = $env:USERPROFILE
        if ($userHome -and $Path.StartsWith($userHome, [StringComparison]::OrdinalIgnoreCase)) {
            return '~' + $Path.Substring($userHome.Length)
        }
        return $Path
    }

    # ---------- Python ----------

    # Returns @{ Path; Version } if the command is Python 3.9+, else $null.
    function Get-PythonInfo([string]$Exe, [string[]]$PreArgs) {
        $ErrorActionPreference = 'Continue'
        $code = 'import sys;v=sys.version_info;print(v[0],v[1],v[2]);print(sys.executable)'
        try {
            $out = @(& $Exe @PreArgs -c $code 2>$null)
        } catch {
            return $null
        }
        if ($LASTEXITCODE -ne 0 -or $out.Count -lt 2) { return $null }
        $parts = ([string]$out[0]).Trim() -split '\s+'
        if ($parts.Count -lt 3) { return $null }
        $major = 0; $minor = 0
        if (-not [int]::TryParse($parts[0], [ref]$major)) { return $null }
        if (-not [int]::TryParse($parts[1], [ref]$minor)) { return $null }
        if ($major -ne 3 -or $minor -lt 9) { return $null }
        $path = ([string]$out[1]).Trim()
        if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
        return @{ Path = $path; Version = ($parts[0..2] -join '.') }
    }

    function Find-SystemPython {
        # The py launcher first, then python / python3 on PATH. The Microsoft Store
        # "python" shortcut that only opens the Store fails the check and is skipped.
        $py = Get-Command py -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($py) {
            $info = Get-PythonInfo $py.Path @('-3')
            if ($info) { return $info }
        }
        foreach ($name in @('python', 'python3')) {
            $cmds = @(Get-Command $name -CommandType Application -All -ErrorAction SilentlyContinue)
            foreach ($cmd in $cmds) {
                $info = Get-PythonInfo $cmd.Path @()
                if ($info) { return $info }
            }
        }
        return $null
    }

    function Find-Uv {
        $cmd = Get-Command uv -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { return $cmd.Path }
        $dirs = New-Object System.Collections.Generic.List[string]
        if ($env:UV_INSTALL_DIR) { $dirs.Add($env:UV_INSTALL_DIR); $dirs.Add((Join-Path $env:UV_INSTALL_DIR 'bin')) }
        if ($env:XDG_BIN_HOME) { $dirs.Add($env:XDG_BIN_HOME) }
        if ($env:XDG_DATA_HOME) { $dirs.Add((Join-Path $env:XDG_DATA_HOME '..\bin')) }
        $dirs.Add((Join-Path $env:USERPROFILE '.local\bin'))
        $dirs.Add((Join-Path $env:USERPROFILE '.cargo\bin'))
        foreach ($d in $dirs) {
            $p = Join-Path $d 'uv.exe'
            if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
        }
        return $null
    }

    function Install-Uv {
        Write-Host '  Python 3.9 or newer was not found.'
        Write-Host '  Installing uv (official installer from astral.sh) to get Python 3.12. No admin rights needed.'
        $ErrorActionPreference = 'Continue'
        # Official command: powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
        # UV_NO_MODIFY_PATH is a documented uv installer option: we call uv by its full path.
        $oldNoModify = $env:UV_NO_MODIFY_PATH
        $env:UV_NO_MODIFY_PATH = '1'
        try {
            & powershell.exe -NoProfile -ExecutionPolicy ByPass -Command $UvInstallCommand | Out-Host
            $code = $LASTEXITCODE
        } finally {
            $env:UV_NO_MODIFY_PATH = $oldNoModify
        }
        if ($code -ne 0) { throw 'The uv installer failed. See the messages above.' }
        $uv = Find-Uv
        if (-not $uv) { throw 'uv was installed but uv.exe was not found (looked in ~\.local\bin and ~\.cargo\bin).' }
        Add-Done "Installed uv: $(Format-Path $uv)"
        return $uv
    }

    function Initialize-Python {
        Write-Step 'Checking Python (3.9 or newer)'
        $info = Find-SystemPython
        if ($info) {
            Write-Ok "Found Python $($info.Version): $(Format-Path $info.Path)"
            Add-Done "Python: using $(Format-Path $info.Path) (version $($info.Version))"
            return $info.Path
        }
        $uv = Find-Uv
        if ($uv) { Write-Ok "Found uv: $(Format-Path $uv)" } else { $uv = Install-Uv }

        Write-Host '  Getting Python 3.12 with uv (already there = nothing to download)...'
        $ErrorActionPreference = 'Continue'
        & $uv python install 3.12 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'uv could not install Python 3.12. See the messages above.' }
        # --system skips virtual environments; older uv versions do not know it, so try without.
        $found = @(& $uv python find --system 3.12 2>$null)
        if ($LASTEXITCODE -ne 0 -or $found.Count -eq 0) { $found = @(& $uv python find 3.12 2>$null) }
        if ($LASTEXITCODE -ne 0 -or $found.Count -eq 0) { throw 'uv installed Python 3.12 but could not find it.' }
        $foundPath = ([string]$found[0]).Trim()
        $info = Get-PythonInfo $foundPath @()
        if (-not $info) { throw "The Python that uv installed ($foundPath) does not start." }
        Write-Ok "Python $($info.Version): $(Format-Path $info.Path)"
        Add-Done "Python: Python $($info.Version) from uv: $(Format-Path $info.Path)"
        return $info.Path
    }

    # ---------- app ----------

    function Find-Git {
        $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($git) { return $git.Path }
        return $null
    }

    # Runs git without ever stopping to ask for a password. Returns $true on success.
    function Invoke-Git([string[]]$GitArgs) {
        $ErrorActionPreference = 'Continue'
        $oldPrompt = $env:GIT_TERMINAL_PROMPT
        $oldGcm = $env:GCM_INTERACTIVE
        $env:GIT_TERMINAL_PROMPT = '0'
        $env:GCM_INTERACTIVE = 'never'
        try {
            & $State.GitExe @GitArgs | Out-Host
            return ($LASTEXITCODE -eq 0)
        } catch {
            return $false
        } finally {
            $env:GIT_TERMINAL_PROMPT = $oldPrompt
            $env:GCM_INTERACTIVE = $oldGcm
        }
    }

    # Puts a fresh copy of the repo in "$TmpDir\app" and returns how it was fetched.
    function Get-FreshCopy([string]$TmpDir) {
        $newDir = Join-Path $TmpDir 'app'
        if ($State.GitExe) {
            Write-Host '  Downloading with git...'
            if (Invoke-Git @('clone', '--quiet', '--depth', '1', '--single-branch', '--branch', $UaiBranch, $RepoUrl, $newDir)) {
                if (Test-Path -LiteralPath (Join-Path $newDir 'uai.py')) { return 'git clone' }
            }
            Write-Warn 'git clone failed, trying the zip download instead.'
            if (Test-Path -LiteralPath $newDir) { Remove-Item -LiteralPath $newDir -Recurse -Force }
        }
        Write-Host '  Downloading the zip from GitHub...'
        $zip = Join-Path $TmpDir 'main.zip'
        $unzipped = Join-Path $TmpDir 'unzipped'
        try {
            # This repository is private. Prefer an explicit token, then GitHub CLI
            # authentication; never print the token or put it in the URL.
            $token = $env:GH_TOKEN
            if (-not $token) { $token = $env:GITHUB_TOKEN }
            if (-not $token) {
                $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($gh) {
                    $tokenLines = @(& $gh.Path auth token 2>$null)
                    if ($LASTEXITCODE -eq 0 -and $tokenLines.Count -gt 0) { $token = ([string]$tokenLines[0]).Trim() }
                }
            }
            if ($token) {
                Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing -Headers @{ Authorization = "Bearer $token" }
            } else {
                Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing
            }
        } catch {
            throw "Could not download the private repository ZIP. Install Git with Git Credential Manager or authenticate GitHub CLI (gh auth login), then retry. Details: $($_.Exception.Message)"
        }
        try {
            Expand-Archive -LiteralPath $zip -DestinationPath $unzipped -Force
        } catch {
            throw "Could not unpack the downloaded zip. ($($_.Exception.Message))"
        }
        $top = Get-ChildItem -LiteralPath $unzipped -Directory | Select-Object -First 1
        if (-not $top) { throw 'The downloaded zip is empty.' }
        Move-Item -LiteralPath $top.FullName -Destination $newDir
        return 'zip download'
    }

    function Initialize-App([string]$AppDir, [string]$TmpDir) {
        Write-Step "Getting the app into $(Format-Path $AppDir)"
        if ((Test-Path -LiteralPath (Join-Path $AppDir '.git')) -and $State.GitExe) {
            # Never pull the repository's default branch. Refuse to switch a modified
            # working tree, then explicitly fetch and check out the requested branch.
            $status = @(& $State.GitExe -C $AppDir status --porcelain 2>$null)
            if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the existing Git checkout.' }
            if ($status.Count -gt 0) { throw "The existing app folder has local changes. Back it up or move it aside before updating: $(Format-Path $AppDir)" }
            if (-not (Invoke-Git @('-C', $AppDir, 'fetch', '--depth', '1', 'origin', $UaiBranch))) {
                throw "Could not fetch branch '$UaiBranch'. Check repository access and credentials."
            }
            if (-not (Invoke-Git @('-C', $AppDir, 'checkout', '--quiet', '-B', $UaiBranch, 'FETCH_HEAD'))) {
                throw "Could not switch the existing checkout to '$UaiBranch'."
            }
            if (-not (Test-Path -LiteralPath (Join-Path $AppDir 'uai.py'))) {
                throw "$(Format-Path $AppDir) has no uai.py. Check the selected branch."
            }
            Write-Ok "Updated from branch $UaiBranch"
            Add-Done "App: updated $(Format-Path $AppDir) from branch $UaiBranch"
            return
        }

        $how = Get-FreshCopy $TmpDir
        $newDir = Join-Path $TmpDir 'app'
        if (-not (Test-Path -LiteralPath (Join-Path $newDir 'uai.py'))) {
            throw 'The downloaded copy has no uai.py. Please report this at github.com/corre00/corre-uncensored-ai/issues'
        }
        if (Test-Path -LiteralPath $AppDir) {
            # Swap the old copy for the new one. Only our own app folder is replaced.
            $oldDir = Join-Path $TmpDir 'app-old'
            try {
                Move-Item -LiteralPath $AppDir -Destination $oldDir
            } catch {
                throw "Could not replace $(Format-Path $AppDir). Close any window where uai is running, then try again."
            }
            try {
                Move-Item -LiteralPath $newDir -Destination $AppDir
            } catch {
                Move-Item -LiteralPath $oldDir -Destination $AppDir -ErrorAction SilentlyContinue
                throw "Could not put the new copy in $(Format-Path $AppDir). ($($_.Exception.Message))"
            }
            Write-Ok "Updated ($how)"
            Add-Done "App: replaced $(Format-Path $AppDir) with a fresh copy ($how)"
        } else {
            Move-Item -LiteralPath $newDir -Destination $AppDir
            Write-Ok "Installed ($how)"
            Add-Done "App: downloaded to $(Format-Path $AppDir) ($how)"
        }
    }

    # ---------- launcher + PATH ----------

    function New-Launcher([string]$BinDir, [string]$PythonPath) {
        Write-Step 'Creating the uai command'
        New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
        $launcher = Join-Path $BinDir 'uai.cmd'

        # Write the Python path relative to %LOCALAPPDATA% / %APPDATA% / %USERPROFILE% when possible,
        # so user names with special letters keep working. A literal % must be doubled.
        $pyText = $PythonPath.Replace('%', '%%')
        foreach ($var in @('LOCALAPPDATA', 'APPDATA', 'USERPROFILE')) {
            $base = [Environment]::GetEnvironmentVariable($var)
            if ($base -and $PythonPath.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) {
                $pyText = "%$var%" + $PythonPath.Substring($base.Length).Replace('%', '%%')
                break
            }
        }
        $lines = @(
            '@echo off',
            'rem uncensored-ai launcher (made by install.ps1). Safe to delete; run the installer again to recreate it.',
            'setlocal',
            "set `"UAI_PY=$pyText`"",
            'rem If that Python moved (for example after an upgrade), use one from PATH.',
            'if not exist "%UAI_PY%" set "UAI_PY=python"',
            '"%UAI_PY%" "%~dp0..\app\uai.py" %*',
            'exit /b %ERRORLEVEL%'
        )
        $content = ($lines -join "`r`n") + "`r`n"
        # cmd.exe reads .cmd files in the console (OEM) code page.
        try {
            $encoding = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
        } catch {
            $encoding = New-Object System.Text.UTF8Encoding($false)
        }
        [System.IO.File]::WriteAllText($launcher, $content, $encoding)
        Write-Ok (Format-Path $launcher)
        Add-Done "Launcher: $(Format-Path $launcher)"
        return $launcher
    }

    # Adds a folder to the USER PATH (HKCU\Environment), keeping %VARS% in it unexpanded.
    function Add-UserPath([string]$Dir) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
        if (-not $key) { $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment') }
        try {
            $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $want = $Dir.TrimEnd('\')
            $parts = @($raw -split ';' | Where-Object { $_.Trim() -ne '' })
            foreach ($p in $parts) {
                $expanded = [Environment]::ExpandEnvironmentVariables($p.Trim()).TrimEnd('\')
                if ($expanded -ieq $want) { return $false }
            }
            if ($raw.Trim() -eq '') { $newValue = $Dir }
            elseif ($raw.EndsWith(';')) { $newValue = $raw + $Dir }
            else { $newValue = $raw + ';' + $Dir }
            $key.SetValue('Path', $newValue, [Microsoft.Win32.RegistryValueKind]::ExpandString)
        } finally {
            $key.Close()
        }
        # Setting and clearing a variable through .NET tells open programs (Explorer,
        # new terminals) that the environment changed, so new windows see the new PATH.
        try {
            [Environment]::SetEnvironmentVariable('UAI_INSTALLER_REFRESH', '1', 'User')
            [Environment]::SetEnvironmentVariable('UAI_INSTALLER_REFRESH', $null, 'User')
        } catch { }
        return $true
    }

    function Initialize-Path([string]$BinDir) {
        if (Add-UserPath $BinDir) {
            Write-Ok "Added $(Format-Path $BinDir) to your user PATH"
            Add-Done "PATH: added $(Format-Path $BinDir) to your user PATH (new windows will see it)"
        } else {
            Add-Done "PATH: $(Format-Path $BinDir) is already in your user PATH"
        }
        # Make `uai` work in this window too.
        $inSession = @($env:Path -split ';' | Where-Object { $_.TrimEnd('\') -ieq $BinDir.TrimEnd('\') })
        if ($inSession.Count -eq 0) { $env:Path = $env:Path.TrimEnd(';') + ';' + $BinDir }
    }

    # ---------- main ----------

    function Invoke-Main {
        if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
            throw "This is the Windows installer. On macOS or Linux, open a terminal and run: $UnixCommand"
        }
        $psv = $PSVersionTable.PSVersion
        if ($psv.Major -lt 5 -or ($psv.Major -eq 5 -and $psv.Minor -lt 1)) {
            throw "PowerShell $psv is too old. Install Windows Management Framework 5.1 or PowerShell 7, then try again."
        }
        if (-not $env:USERPROFILE) { throw 'USERPROFILE is not set.' }
        try {
            # GitHub needs TLS 1.2; old Windows PowerShell setups may not enable it by default.
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        } catch { }

        $uaiHome = Join-Path $env:USERPROFILE '.uncensored-ai'
        if ($env:UAI_HOME) { $uaiHome = $env:UAI_HOME }
        $appDir = Join-Path $uaiHome 'app'
        $binDir = Join-Path $uaiHome 'bin'

        Write-Line 'all-uncensored-ai installer (Windows). Safe to run again.' 'White'
        $State.GitExe = Find-Git

        New-Item -ItemType Directory -Force -Path $uaiHome | Out-Null
        # Leftovers from an interrupted earlier run (only our own .install-* folders).
        Get-ChildItem -LiteralPath $uaiHome -Directory -Force -Filter '.install-*' -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        $tmpDir = Join-Path $uaiHome ('.install-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
        try {
            $python = Initialize-Python
            Initialize-App $appDir $tmpDir
            $launcher = New-Launcher $binDir $python
            Initialize-Path $binDir
        } finally {
            if (Test-Path -LiteralPath $tmpDir) {
                Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        Write-Step 'Done. What this installer did:'
        foreach ($line in $Done) { Write-Host $line }
        Write-Host ''
        Write-Host '  In new PowerShell or Command Prompt windows, just type: uai'

        if ($env:UAI_NO_RUN) {
            Write-Host ''
            Write-Host 'UAI_NO_RUN is set, so uai was not started. Start it any time with: uai'
            return
        }
        if ($env:UAI_MODEL) {
            if ($env:UAI_MODEL -notmatch '^[A-Za-z0-9][A-Za-z0-9._:/-]{0,199}$') { throw "UAI_MODEL is not a model id from the list: $($env:UAI_MODEL)" }
            Write-Step "Installing $($env:UAI_MODEL)"
            & $launcher install $env:UAI_MODEL
            if ($LASTEXITCODE -ne 0) { Write-Host "uai stopped with an error. You can try again with: uai install $($env:UAI_MODEL)" }
            return
        }
        Write-Step 'Starting uai'
        & $launcher
        if ($LASTEXITCODE -ne 0) { Write-Host 'uai stopped with an error. You can start it again with: uai' }
    }

    try {
        Invoke-Main
    } catch {
        Write-Host ''
        Write-Line "Error: $($_.Exception.Message)" 'Red'
        Write-Host 'Fix the problem above, then run the same install command again (it is safe to repeat).'
    }
}
