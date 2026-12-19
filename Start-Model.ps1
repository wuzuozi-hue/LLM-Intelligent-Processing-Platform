param([Parameter(Mandatory=$true)][string]$Mode)
$ErrorActionPreference='Stop'
$lab=Join-Path $env:LOCALAPPDATA Chat2DataLab
$python=Join-Path $HOME '.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
if (!(Test-Path $python)) { $python=(Get-Command python.exe).Source }
$dir=Join-Path $lab qwen
function Test-Qwen {
    try { return (Invoke-RestMethod http://127.0.0.1:11542/health -TimeoutSec 2).status -eq 'ok' }
    catch { return $false }
}
if ($Mode -eq 'qwen3:4b' -and !(Test-Qwen)) {
    $server=Start-Process -WindowStyle Hidden -FilePath "$dir\llama-server.exe" -WorkingDirectory $dir -ArgumentList '-m qwen3-4b.gguf --alias qwen3:4b --host 127.0.0.1 --port 11542 -ngl 99 -c 8192 -np 1 --reasoning off' -RedirectStandardOutput "$lab\llama.out" -RedirectStandardError "$lab\llama.err" -PassThru
    for ($i=0;$i -lt 45 -and !(Test-Qwen);$i++){
        if ($server.HasExited) { throw "Qwen failed. See $lab\llama.err" }
        Start-Sleep 1
    }
    if (!(Test-Qwen)) { throw 'Qwen initialization timed out.' }
}
$stateFile=Join-Path $lab 'adapter.json'
$scriptPath=Join-Path $PSScriptRoot 'chat2Data\model\run.py'
$sha=[System.Security.Cryptography.SHA256]::Create()
try {
    $version=(Get-ChildItem "$PSScriptRoot\chat2Data\model\*.py" | Sort-Object Name | ForEach-Object {
        [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($_.FullName))).Replace('-','')
    }) -join '-'
} finally { $sha.Dispose() }
if ($Mode -eq 'deepseek-flash') {
    $encrypted = Get-Content "$lab\deepseek.dpapi" -Raw
    $version += (Get-Item "$lab\deepseek.dpapi").LastWriteTimeUtc.Ticks
}
if (Test-Path $stateFile) {
    $state=Get-Content $stateFile -Raw | ConvertFrom-Json
    $old=Get-CimInstance Win32_Process -Filter ("ProcessId=" + [int]$state.process)
    if ($old -and $old.Name -eq 'python.exe' -and $old.CommandLine.Contains($scriptPath)) {
        if ($state.mode -eq $Mode -and $state.version -eq $version) { return }
        Stop-Process -Id $old.ProcessId
        Start-Sleep 2
    }
}
try {
    if ($Mode -eq 'deepseek-flash') {
        $secret=ConvertTo-SecureString ($encrypted.Trim())
        $env:CHAT2DATA_DEEPSEEK_KEY=[Net.NetworkCredential]::new('',$secret).Password
    }
    $proc=Start-Process -WindowStyle Hidden -FilePath $python -ArgumentList ('-B "'+$scriptPath+'" '+$Mode) -RedirectStandardError "$lab\bridge.err" -RedirectStandardOutput "$lab\bridge.out" -PassThru
} finally {
    Remove-Item Env:CHAT2DATA_DEEPSEEK_KEY -ErrorAction SilentlyContinue
}
for ($i=0;$i -lt 20;$i++) {
    Start-Sleep 1
    if ($proc.HasExited) { throw "Model adapter exited. See $lab\bridge.err" }
    if (Select-String -Path "$lab\bridge.out" -Pattern '^READY' -Quiet) {
        @{process=$proc.Id; mode=$Mode; version=$version} | ConvertTo-Json | Set-Content $stateFile
        Write-Host "Model ready: $Mode"
        return
    }
}
throw "Model adapter timeout. See $lab\bridge.err"
