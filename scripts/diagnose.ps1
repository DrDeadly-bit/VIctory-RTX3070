# Runs the title for a while and records why it is slow on this PC: the title's
# own log (frame lines, memory lines) beside per-core CPU, GPU, VRAM, RAM and paging
# counters, then zips it all.
#   scripts\diagnose.ps1 -Exe <path of your own copy's executable>
# -Seconds      how long to run (default 300); walk around the same street meanwhile
# -NoLowSpec    run without play.ps1's -LowSpec preset
# -More         other settings, passed to play.ps1: -More @{VICTORY_OUTPUT='1280x720'}
# Run it from a normal window, not as administrator.
param(
    [Parameter(Mandatory)][string]$Exe,
    [int]$Seconds = 300,
    [switch]$NoLowSpec,
    [hashtable]$More = @{}
)
$ErrorActionPreference = 'Continue'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$out = Join-Path $env:LOCALAPPDATA "victory\diagnose\$stamp"
New-Item -ItemType Directory -Force -Path $out | Out-Null
Write-Host "Writing to $out"

# --- The PC ---------------------------------------------------------------------
$sys = [ordered]@{}
$sys.cpu = (Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed)
$sys.ram_gb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$sys.gpus = (Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion, AdapterRAM)
$sys.pagefile = (Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage)
$sys.pagefile_auto = (Get-CimInstance Win32_ComputerSystem).AutomaticManagedPagefile
$sys.os = (Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber)
$sys.power_plan = (powercfg /getactivescheme) -join ' '
try {
    $sys.hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction Stop).HwSchMode
} catch { $sys.hags = 'not set' }
$sys.free_ram_mb_before = (Get-Counter '\Memory\Available MBytes').CounterSamples[0].CookedValue
$sys.top_processes_by_ram = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 15 Name, @{n = 'MB'; e = { [int]($_.WorkingSet64 / 1MB) } }
$sys | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $out 'system.json')

$smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if ($smi) { & nvidia-smi -q | Set-Content (Join-Path $out 'nvidia-smi-before.txt') }

# --- Per-thread CPU of the title, a few times during the run ----------------------
function Save-Threads($name) {
    $p = Get-Process victory -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { return }
    $p.Threads | Sort-Object TotalProcessorTime -Descending | Select-Object -First 40 Id, PriorityLevel, ThreadState, WaitReason,
        @{n = 'cpu_s'; e = { [math]::Round($_.TotalProcessorTime.TotalSeconds, 1) } } |
        Export-Csv (Join-Path $out "threads-$name.csv") -NoTypeInformation
}

# --- Counters, every 2 s, once the title's process is there ---------------------
function Start-Counters {
    $script:counterJob = Start-Job -ArgumentList $out, $Seconds -ScriptBlock {
        param($out, $Seconds)
        $paths = @(
            '\Processor(*)\% Processor Time',
            '\Memory\Available MBytes',
            '\Memory\Pages/sec',
            '\Memory\Page Faults/sec',
            '\Memory\Committed Bytes',
            '\Paging File(_Total)\% Usage',
            '\Process(victory)\% Processor Time',
            '\Process(victory)\Private Bytes',
            '\Process(victory)\Working Set',
            '\Process(victory)\Thread Count',
            '\GPU Engine(*engtype_3D)\Utilization Percentage',
            '\GPU Process Memory(*)\Dedicated Usage',
            '\GPU Process Memory(*)\Shared Usage'
        )
        $samples = [int](($Seconds + 60) / 2)
        Get-Counter -Counter $paths -SampleInterval 2 -MaxSamples $samples -ErrorAction SilentlyContinue |
            Export-Counter -Path (Join-Path $out 'counters.csv') -FileFormat CSV -Force
    }
    $script:smiJob = $null
    if ($smi) {
        $script:smiJob = Start-Job -ArgumentList $out, $smi.Source -ScriptBlock {
            param($out, $exe)
            & $exe --query-gpu=timestamp,utilization.gpu,utilization.memory,memory.used,memory.total,clocks.gr,clocks.mem,power.draw,temperature.gpu,pstate,clocks_throttle_reasons.active --format=csv -l 1 |
                Set-Content (Join-Path $out 'nvidia-smi.csv')
        }
    }

}

# --- The run ---------------------------------------------------------------------
function Quote($v) { "'" + ($v -replace "'", "''") + "'" }
$more = @{ VICTORY_PANEL = '1'; VICTORY_MEMORY_CATEGORIES = '1' }
foreach ($k in $More.Keys) { $more[$k] = $More[$k] }
$pairs = ($more.GetEnumerator() | ForEach-Object { "$($_.Key)=$(Quote $_.Value)" }) -join '; '
$command = "& $(Quote (Join-Path $PSScriptRoot 'play.ps1')) -Exe $(Quote $Exe) -More @{$pairs}"
if (-not $NoLowSpec) { $command += ' -LowSpec' }
$playArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $command)
$command | Set-Content (Join-Path $out 'command.txt')
$log = Join-Path $out 'victory-stdout.log'
$err = Join-Path $out 'victory-stderr.log'
Write-Host "Starting the title for $Seconds s. Go into the world and walk around the same street."
$runner = Start-Process powershell -ArgumentList $playArgs -RedirectStandardOutput $log -RedirectStandardError $err -PassThru -WindowStyle Minimized
$waited = 0
while (-not $runner.HasExited -and -not (Get-Process victory -ErrorAction SilentlyContinue) -and $waited -lt 120) {
    Start-Sleep -Seconds 1; $waited++
}
$counterJob = $null; $smiJob = $null
Start-Counters
$start = Get-Date
$marks = @(60, [int]($Seconds / 2), $Seconds - 10)
while (-not $runner.HasExited -and ((Get-Date) - $start).TotalSeconds -lt $Seconds) {
    Start-Sleep -Seconds 5
    $t = [int]((Get-Date) - $start).TotalSeconds
    foreach ($m in $marks) { if ($t -ge $m -and $t -lt $m + 5) { Save-Threads "$($m)s" } }
}
$exited = $runner.HasExited
Get-Process victory -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 3

if ($counterJob) { Stop-Job $counterJob -ErrorAction SilentlyContinue; Receive-Job $counterJob -ErrorAction SilentlyContinue | Out-Null }
if ($smiJob) { Stop-Job $smiJob; Receive-Job $smiJob -ErrorAction SilentlyContinue | Out-Null }
Get-Job | Remove-Job -Force -ErrorAction SilentlyContinue

$cache = if ($env:VICTORY_CACHE_DIR) { $env:VICTORY_CACHE_DIR } else { Join-Path $env:LOCALAPPDATA 'victory\cache' }
Get-ChildItem $cache -Filter 'crashes.log' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 3 |
    ForEach-Object { Copy-Item $_.FullName (Join-Path $out "crashes-$($_.Directory.Name).log") }
Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = $start; ProviderName = 'nvlddmkm', 'Display' } -ErrorAction SilentlyContinue |
    Select-Object TimeCreated, Id, ProviderName, Message | Export-Csv (Join-Path $out 'driver-events.csv') -NoTypeInformation
"exited_by_itself=$exited; ran_s=$([int]((Get-Date) - $start).TotalSeconds)" | Set-Content (Join-Path $out 'run.txt')

$zip = "$out.zip"
Compress-Archive -Path "$out\*" -DestinationPath $zip -Force
Write-Host ''
Write-Host "Done: $zip"
Write-Host 'It holds counters and logs only, no game files. Send that zip back.'
