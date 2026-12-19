param([switch]$BuildOnly,[switch]$NoBrowser)
$ErrorActionPreference='Stop'
$r=Join-Path $env:LOCALAPPDATA Chat2DataLab
$envFile=Join-Path $PSScriptRoot 'chat2Data\.env'
& "$PSScriptRoot\Open-Chat2Data.ps1" -NoBrowser
$ip=Get-Content "$r/guest-ip.txt"
$opts=@('-i',"$r/ssh/id_ed25519",'-o',"UserKnownHostsFile=$r/ssh/known_hosts",'-o','HostKeyAlias=chat2data-lab','-o','StrictHostKeyChecking=yes','-o','BatchMode=yes','-o','KexAlgorithms=curve25519-sha256')
$target="chatlab@$ip"
$hashes=@{
    'xlsx.tar.gz'='EE669045DB9F4B592574EBF0259D4492F4FF84C4BB09A56ACA5978F3D10F8452'
    'sdk.tar.gz'='1FDA9F3AFD4046077B11036194DC6E675FB5020A6B1425B243AFD9F6E41D4E76'
    'sqlite-amalgamation-3370200/sqlite3.h'='C0D27886483ECC4527FC06CACAA1EE4A2766CC57C17E100864DAC0F26EDCD79C'
}
foreach ($name in $hashes.Keys) {
    if ((Get-FileHash "$r/$name").Hash -ne $hashes[$name]) {throw "Unexpected dependency: $name"}
}
$archive=Join-Path $r 'full-code.tar.gz'
& tar.exe -czf $archive --exclude=build --exclude=protoCode -C "$PSScriptRoot/chat2Data" CMakeLists.txt common proto data svc_userService svc_dbService svc_gatewayService svc_aiService svc_fileService svc_excelParserService svc_notifyService build-all.sh package-all.sh dockerfile.full -C $PSScriptRoot tests/mail_probe.cc tests/mail_probe.sh tests/mail_probe.py
if ($LASTEXITCODE) {throw 'Could not package sources.'}
& scp.exe -q -p @opts $archive "$r/xlsx.tar.gz" "$r/sdk.tar.gz" "$r/sqlite-amalgamation-3370200/sqlite3.h" ("${target}:")
if ($LASTEXITCODE) {throw 'Could not transfer source dependencies.'}
$build='mkdir -p ~/source-test && cd ~/source-test && tar -xzf ../full-code.tar.gz && cp -p ../sqlite3.h . && mkdir -p xlsx sdk && tar -xzf ../xlsx.tar.gz --strip-components=1 -C xlsx && tar -xzf ../sdk.tar.gz -C sdk && bash package-all.sh'
& ssh.exe @opts $target $build
if ($LASTEXITCODE) {throw 'Build failed. The running deployment has not changed.'}
if (!$BuildOnly) {
    $lines=@(Get-Content $envFile -Encoding UTF8 | Where-Object { $_ -notmatch '^CHAT2DATA_IMAGE=' })
    $lines+='CHAT2DATA_IMAGE=chat2data-local:source'
    [IO.File]::WriteAllText($envFile,(($lines -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
    & "$PSScriptRoot\Open-Chat2Data.ps1" -SyncModel -WebOnly -NoBrowser:$NoBrowser
}
