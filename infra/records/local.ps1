param([ValidateSet('start', 'stop', 'status')] [string]$Action = 'start')
$ErrorActionPreference = 'Stop'
$compose = Join-Path $PSScriptRoot 'compose.yaml'
# Process-local test credentials. Never load a personal project URL or CLI link.
$env:LOCAL_DB_PASSWORD = [guid]::NewGuid().ToString('N')
$env:LOCAL_JWT_SECRET = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
try {
    $argsLocal = @('--project-name', 'gg-records-dev', '--file', $compose)
    if ($Action -eq 'stop') {
        docker compose @argsLocal down
    } elseif ($Action -eq 'status') {
        docker compose @argsLocal ps
    } else {
        $running = docker compose @argsLocal ps --status running --services
        if ($LASTEXITCODE -ne 0) { throw 'Docker Desktop is not ready.' }
        if ($running) {
            if ('gateway' -notin $running) { throw 'Partial stack. Check status before stopping the test DB.' }
        } else {
            docker compose @argsLocal up -d --wait --wait-timeout 120
            if ($LASTEXITCODE -ne 0) { throw 'Local startup failed.' }
        }
        $address = docker compose @argsLocal port gateway 80
        if ($address -ne '127.0.0.1:55321') { throw 'Unexpected gateway binding.' }
        Invoke-RestMethod 'http://127.0.0.1:55321/auth/v1/health' -MaximumRedirection 0 -TimeoutSec 5
    }
    if ($LASTEXITCODE -ne 0) { throw 'Docker Compose failed.' }
} finally {
    $env:LOCAL_DB_PASSWORD = $null
    $env:LOCAL_JWT_SECRET = $null
}
