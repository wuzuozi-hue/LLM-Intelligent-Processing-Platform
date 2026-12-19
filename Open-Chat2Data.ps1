param([switch]$NoBrowser, [switch]$Deploy, [switch]$WebOnly, [switch]$SyncModel)
if ($WebOnly -and $Deploy) { throw "Choose either -WebOnly or -Deploy." }

$activeEnv=Join-Path $PSScriptRoot 'chat2Data/.env'
if ($Deploy -and (Test-Path $activeEnv) -and (Select-String -Quiet -Path $activeEnv -Pattern '^CHAT2DATA_IMAGE=chat2data-local:source$')) {
    & (Join-Path $PSScriptRoot 'Build-Services.ps1') -NoBrowser:$NoBrowser
    return
}
$ErrorActionPreference = 'Stop'
$lab = Join-Path $env:LOCALAPPDATA 'Chat2DataLab'
$vmx = Join-Path $lab 'chat2data-lab.vmx'
$vmrun = Join-Path ${env:ProgramFiles(x86)} 'VMware\VMware Workstation\vmrun.exe'
$key = Join-Path $lab 'ssh\id_ed25519'
$knownHosts = Join-Path $lab 'ssh\known_hosts'
$addressFile = Join-Path $lab 'guest-ip.txt'
$localUrl = 'http://127.0.0.1:8000'

function Test-Chat2Data {
    try {
        $health = Invoke-RestMethod -Uri "$localUrl/health" -TimeoutSec 2
        if ($health.service -ne 'GatewayService' -or $health.status -ne 'healthy') { return $false }
        $probe = Invoke-RestMethod -Uri "$localUrl/api/user/valid/nickname" -Method Post `
            -ContentType 'application/json' -Body '{"requestId":"launcher-ready","nickname":"Chat2DataLauncherProbe"}' -TimeoutSec 3
        return $null -ne $probe.errorCode -and $probe.errorCode -eq 0
    } catch {
        return $false
    }
}

if ($SyncModel -or $WebOnly -or $Deploy -or !(Test-Chat2Data)) {
    if (!(Test-Path -LiteralPath $vmrun) -or !(Test-Path -LiteralPath $vmx)) {
        throw 'Chat2Data Lab is unavailable. See 本地搭建.md for Docker instructions.'
    }
    if ((& $vmrun -T ws list) -notcontains $vmx) {
        Write-Host 'Starting Chat2Data Lab...'
        & $vmrun -T ws start $vmx nogui
        if ($LASTEXITCODE) {
            Start-Sleep -Seconds 2
            if ((& $vmrun -T ws list) -notcontains $vmx) {
                & $vmrun -T ws start $vmx nogui
                if ($LASTEXITCODE) { throw 'VMware could not start Chat2Data Lab.' }
            }
        }
    }

    $sshOptions = @(
        '-i', $key, '-o', "UserKnownHostsFile=$knownHosts",
        '-o', 'StrictHostKeyChecking=yes', '-o', 'HostKeyAlias=chat2data-lab',
        '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=4',
        '-o', 'KexAlgorithms=curve25519-sha256'
    )
    $cachedIp = Get-Content -LiteralPath $addressFile -ErrorAction SilentlyContinue
    $target = $null
    for ($i = 0; $i -lt 30 -and !$target; $i++) {
        $reportedIp = & $vmrun -T ws getGuestIPAddress $vmx | Select-Object -Last 1
        foreach ($ip in @($reportedIp, $cachedIp) | Select-Object -Unique) {
            if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { continue }
            $candidate = "chatlab@$ip"
            $null = & ssh.exe @sshOptions $candidate true
            if ($LASTEXITCODE -eq 0) {
                $target = $candidate
                break
            }
        }
        if (!$target) { Start-Sleep -Seconds 2 }
    }
    if (!$target) { throw 'Could not connect to the Chat2Data Lab VM.' }

    $project = Join-Path $PSScriptRoot 'chat2Data'
    & ssh.exe @sshOptions $target 'mkdir -p ~/chat2data'
    if ($LASTEXITCODE) { throw 'Could not prepare the project directory on the VM.' }

    if ($Deploy -or $WebOnly) {
        Write-Host 'Synchronizing Chat2Data...'
        $archive = Join-Path ([IO.Path]::GetTempPath()) ("chat2data-" + [guid]::NewGuid() + ".tar.gz")
        try {
            $manifest = @('.dockerignore', 'compose.local.yml', 'dockerfile', 'entrypoint.sh',
                'start-local.sh', 'CMakeLists.txt', 'bin', 'common', 'data', 'proto', 'svc_userService')
            if ($WebOnly) { $manifest = @('bin/www', 'compose.local.yml', 'start-local.sh') }
            & tar.exe -czf $archive -C $project @manifest
            if ($LASTEXITCODE) { throw 'Could not create the deployment archive.' }
            $remoteArchive = [IO.Path]::GetFileName($archive)
            & scp.exe -q @sshOptions $archive ("${target}:$remoteArchive")
            if ($LASTEXITCODE) { throw 'Could not transfer the deployment archive.' }
            if (!$WebOnly -and (Test-Path -LiteralPath (Join-Path $project '.env'))) {
                & scp.exe -q @sshOptions (Join-Path $project '.env') ("${target}:chat2data/.env.next")
                if ($LASTEXITCODE) { throw 'Could not transfer the local environment configuration.' }
            }
            $buildCommand = 'cd ~/chat2data && tar -xzf ~/{0} && rm -f ~/{0} && if test -f .env.next; then chmod 600 .env.next && mv .env.next .env; fi && sudo -n docker build -t chat2data-local:course -f dockerfile .' -f $remoteArchive
            if ($WebOnly) {
                $buildCommand = 'cd ~/chat2data && tar -xzf ~/{0} && rm -f ~/{0} && sudo -n docker compose -f compose.local.yml config -q' -f $remoteArchive
            }
            & ssh.exe @sshOptions $target $buildCommand
            if ($LASTEXITCODE) { throw 'Could not build the updated project on the VM.' }
        } finally {
            if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive }
        }
    } else {
        & scp.exe -q @sshOptions (Join-Path $project 'start-local.sh') ("${target}:chat2data/")
        if ($LASTEXITCODE) { throw 'Could not synchronize the startup script.' }
    }

    if ($SyncModel) {
        & scp.exe -q @sshOptions (Join-Path $project '.env') ("${target}:chat2data/.env.next")
        if ($LASTEXITCODE) { throw 'Model configuration transfer failed.' }
        & ssh.exe @sshOptions $target 'cd ~/chat2data && chmod 600 .env.next && mv .env.next .env'
        if ($LASTEXITCODE) { throw 'Model configuration update failed.' }
    }
    Write-Host 'Waiting for Chat2Data services...'
    & ssh.exe @sshOptions $target 'cd ~/chat2data && sudo -n bash start-local.sh'
    if ($LASTEXITCODE) { throw 'The Chat2Data containers could not start.' }

    if (!(Test-Chat2Data)) {
        $tunnelArgs = $sshOptions + @(
            '-N', '-o', 'ExitOnForwardFailure=yes', '-o', 'ServerAliveInterval=30',
            '-L', '127.0.0.1:8000:127.0.0.1:8000', $target
        )
        $argLine = ($tunnelArgs | ForEach-Object { '"' + $_ + '"' }) -join ' '
        $tunnel = Start-Process -FilePath ssh.exe -ArgumentList $argLine -WindowStyle Hidden -PassThru
        for ($i = 0; $i -lt 15 -and !(Test-Chat2Data); $i++) {
            if ($tunnel.HasExited) { throw 'Could not open the local SSH tunnel on port 8000.' }
            Start-Sleep -Seconds 1
        }
        if (!(Test-Chat2Data)) { throw 'The gateway did not respond on port 8000.' }
    }
}

$envFile=Join-Path $PSScriptRoot 'chat2Data\.env'
if (Test-Path $envFile) {
    $settings=Get-Content $envFile
    if ($settings -contains 'CHAT2DATA_OLLAMA_ENDPOINT=http://host.docker.internal:11544') {
        $mode=($settings | Where-Object { $_ -match '^CHAT2DATA_OLLAMA_MODEL=' }) -replace '^CHAT2DATA_OLLAMA_MODEL=',''
        if ($mode -in @('qwen3:4b','deepseek-flash')) {
            & (Join-Path $PSScriptRoot 'Start-Model.ps1') -Mode $mode
        }
    }
}
Write-Host "Chat2Data is ready at $localUrl"
if (!$NoBrowser) { Start-Process $localUrl }
