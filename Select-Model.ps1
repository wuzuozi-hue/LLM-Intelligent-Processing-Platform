param([ValidateSet('DeepSeek','Qwen')][string]$Provider='DeepSeek',[switch]$ResetKey,[switch]$NoBrowser)
$ErrorActionPreference='Stop'
$lab=Join-Path $env:LOCALAPPDATA Chat2DataLab
$path=Join-Path $PSScriptRoot 'chat2Data\.env'
$secretPath=Join-Path $lab 'deepseek.dpapi'
$model='qwen3:4b'
if ($Provider -eq 'DeepSeek') {
    $model='deepseek-flash'
    Write-Host 'DeepSeek uses a paid API. Questions, field names and query results will be sent to api.deepseek.com.'
    if (!$ResetKey -and (Test-Path $secretPath)) {
        $secret=ConvertTo-SecureString ((Get-Content $secretPath -Raw).Trim())
    } elseif (!$ResetKey -and $env:DEEPSEEK_API_KEY) {
        $secret=ConvertTo-SecureString $env:DEEPSEEK_API_KEY -AsPlainText -Force
    } else {
        $secret=Read-Host 'DeepSeek API key (hidden, leave empty to cancel)' -AsSecureString
    }
    if (!$secret.Length) {return}
    try {
        $token=[Net.NetworkCredential]::new('',$secret).Password
        $list=Invoke-RestMethod -Uri 'https://api.deepseek.com/models' -Headers @{Authorization=('Bearer '+$token)} -TimeoutSec 20 -MaximumRedirection 0
        if ($list.data.id -notcontains $model) {throw 'Model unavailable'}
    } catch {
        throw 'DeepSeek model or key unavailable. Check network, model access and API key. Current model unchanged.'
    } finally { $token=$null }
    ConvertFrom-SecureString $secret | Set-Content -LiteralPath $secretPath -Encoding Ascii
}
$lines=@()
if (Test-Path $path) {
    $lines=@(Get-Content $path -Encoding UTF8 | Where-Object {$_ -notmatch '^CHAT2DATA_OLLAMA_(MODEL|ENDPOINT)='})
}
$lines+="CHAT2DATA_OLLAMA_MODEL=$model"
$lines+='CHAT2DATA_OLLAMA_ENDPOINT=http://host.docker.internal:11544'
[IO.File]::WriteAllText($path,(($lines -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
& (Join-Path $PSScriptRoot 'Open-Chat2Data.ps1') -SyncModel -NoBrowser:$NoBrowser
