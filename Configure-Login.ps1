$ErrorActionPreference='Stop'
$envFile=Join-Path $PSScriptRoot 'chat2Data\.env'
if (!(Test-Path -LiteralPath $envFile)) { throw 'Initialize Chat2Data first.' }
function Read-LoginSecret([string]$label) {
    $secret=Read-Host $label -AsSecureString
    if (!$secret.Length) {throw 'Empty credential. Settings unchanged.'}
    return [Net.NetworkCredential]::new('',$secret).Password
}
Write-Host 'Settings are stored in chat2Data\.env as plain text. Keep it private.'
$mode=Read-Host '1 SMTP sender / 2 Yunpian SMS / Enter to exit'
$settings=@{}
if ($mode -eq '1') {
    $email=(Read-Host 'Sender email').Trim()
    $hostPort=(Read-Host 'SMTP over TLS host:port (e.g. smtp.qq.com:465)').Trim()
    if ($email -notmatch '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' -or
        $hostPort -notmatch '^[a-z0-9.-]+:[0-9]{1,5}$') {throw 'Invalid email or server.'}
    $settings.CHAT2DATA_MAIL_USER=$email
    $settings.CHAT2DATA_MAIL_FROM=$email
    $settings.CHAT2DATA_MAIL_URL="smtps://$hostPort"
    $settings.CHAT2DATA_MAIL_PASSWORD=Read-LoginSecret 'SMTP app password'
} elseif ($mode -eq '2') {
    $text=(Read-Host 'Approved SMS including signature and one {code} placeholder').Trim()
    if ([regex]::Matches($text,'\{code\}').Count -ne 1) {throw 'Include {code} exactly once.'}
    $settings.CHAT2DATA_SMS_TEMPLATE=$text
    $settings.CHAT2DATA_SMS_APIKEY=Read-LoginSecret 'Yunpian API key'
} else {return}
$lines=@(Get-Content -LiteralPath $envFile -Encoding UTF8 | Where-Object { !$settings.ContainsKey(($_ -split '=',2)[0].Trim()) })
foreach ($name in $settings.Keys) {
    $value=$settings[$name]
    if ($value -match "['\\\r\n]" -or ($name -ne 'CHAT2DATA_SMS_TEMPLATE' -and $value -match '\s')) {
        throw 'Unsupported quotes, whitespace or backslash. Settings unchanged.'
    }
    $lines+="$name='$value'"
}
[IO.File]::WriteAllText($envFile,(($lines -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
& "$PSScriptRoot\Open-Chat2Data.ps1" -SyncModel -WebOnly -NoBrowser
