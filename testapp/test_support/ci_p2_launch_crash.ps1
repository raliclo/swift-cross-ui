# Diagnosis only, on the ci-p2-launch-crash branch: P2 dies at launch with 0xC0000409 when four copies start at once.
# Launches one, two and four copies at a time, counts the deaths, and prints from the crash dumps the error code WinUI
# failed fast with. Run by ci.yml after the P1-P10 step. PowerShell 7, ASCII only.
param([switch]$Help)
if ($Help) { Get-Content $PSCommandPath -TotalCount 3; exit 0 }

$since = Get-Date
$dumps = Join-Path $env:RUNNER_TEMP "dumps"
New-Item -ItemType Directory -Force $dumps | Out-Null
$key = "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps"
New-Item -Force $key | Out-Null
Set-ItemProperty $key DumpFolder $dumps
Set-ItemProperty $key DumpType 2 -Type DWord
Set-ItemProperty $key DumpCount 8 -Type DWord

$cdb = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe"
$exe = "testapp/output/P2-WinUI.exe"
if (-not (Test-Path $exe)) { throw "P2 is not built" }

foreach ($set in @(@(1, 200), @(4, 60), @(2, 60))) {
    $copies, $rounds = $set
    $died = 0
    $untitled = 0
    $codes = @{}
    foreach ($i in 1..$rounds) {
        $ps = @(foreach ($k in 1..$copies) { $p = Start-Process -FilePath $exe -PassThru; $null = $p.Handle; $p })
        foreach ($p in $ps) {
            $end = (Get-Date).AddSeconds(15)
            while ((Get-Date) -lt $end) {
                $p.Refresh()
                if ($p.HasExited -or $p.MainWindowTitle) { break }
                Start-Sleep -Milliseconds 100
            }
            if ($p.HasExited) {
                $died++
                $code = "0x{0:X8}" -f $p.ExitCode
                $codes[$code] = 1 + [int]$codes[$code]
            } elseif (-not $p.MainWindowTitle) {
                $untitled++
            }
        }
        foreach ($p in $ps) { if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force; $p.WaitForExit() } }
    }
    $list = ($codes.Keys | ForEach-Object { "$_ x$($codes[$_])" }) -join ", "
    "LAUNCH copies=$copies started=$($copies * $rounds) died=$died untitled=$untitled codes=$list"
}

# Parameter[1] of the exception is the HRESULT; the other threads show what was going on beside it.
Start-Sleep -Seconds 10
$sym = "srv*$env:RUNNER_TEMP\sym*https://msdl.microsoft.com/download/symbols"
$commands = ".exr -1; .ecxr; !gle; kn 60; ~*kn 14; q"
foreach ($dump in Get-ChildItem $dumps -Filter *.dmp) {
    "-- dump $($dump.Name)"
    & $cdb -y $sym -z $dump.FullName -c $commands | Select-Object -Last 400
    $commands = ".exr -1; .ecxr; !gle; kn 12; q"
}

"-- events"
$filter = @{ LogName = "System", "Application"; Level = 1, 2, 3; StartTime = $since }
Get-WinEvent -FilterHashtable $filter -ErrorAction SilentlyContinue | Group-Object ProviderName, Id | ForEach-Object {
    "$($_.Count) x $($_.Name): $($_.Group[0].Message -replace '\s+', ' ')"
}
exit 0
