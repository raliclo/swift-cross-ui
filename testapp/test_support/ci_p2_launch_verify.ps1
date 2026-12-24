# Verification only: launches P2 as shipped many times and fails if any launch dies. Run by ci.yml. PowerShell 7, ASCII only.
param([switch]$Help, [int]$Rounds = 750)
if ($Help) { Get-Content $PSCommandPath -TotalCount 1; exit 0 }
$exe = "testapp/output/P2-WinUI.exe"
if (-not (Test-Path $exe)) { throw "P2 is not built" }
$bad = @(foreach ($round in 1..$Rounds) {
    $p = Start-Process -FilePath $exe -PassThru
    $null = $p.Handle
    $end = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $end) {
        $p.Refresh()
        if ($p.HasExited -or $p.MainWindowTitle) { break }
        Start-Sleep -Milliseconds 50
    }
    if ($p.HasExited) { "0x{0:X8}" -f $p.ExitCode } elseif (-not $p.MainWindowTitle) { "untitled" }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force; $p.WaitForExit() }
})
"LAUNCH shipped started=$Rounds died=$($bad.Count) codes=$(($bad | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', ')"
exit [int]($bad.Count -gt 0)
