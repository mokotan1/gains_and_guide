# Keep the temporary password out of command history and the parent environment.
$ErrorActionPreference = 'Stop'
$node = (Get-Command node -CommandType Application | Select-Object -First 1).Source
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'node_modules/tsx'))) {
    throw 'Run pnpm install --frozen-lockfile in apps/admin first.'
}

$start = [System.Diagnostics.ProcessStartInfo]::new()
$start.FileName = $node
$start.WorkingDirectory = $PSScriptRoot
$start.Arguments = '--import tsx src/local.ts'
$start.UseShellExecute = $false
$start.EnvironmentVariables.Clear()
foreach ($name in 'SystemRoot','WINDIR','TEMP','TMP','PATH') {
    $start.EnvironmentVariables[$name] = [Environment]::GetEnvironmentVariable($name)
}
$start.EnvironmentVariables['ADMIN_DEMO_PORT'] = '4173'
$password = Read-Host 'Demo password (24-128 printable ASCII characters, no spaces)' -AsSecureString
try {
    $start.EnvironmentVariables['ADMIN_DEMO_PASSWORD'] = [System.Net.NetworkCredential]::new('', $password).Password
    $server = [System.Diagnostics.Process]::Start($start)
} finally {
    $start.EnvironmentVariables.Remove('ADMIN_DEMO_PASSWORD')
    $password.Dispose()
}
try {
    Write-Host 'Local demo only. Sign in as admin. Stop with Ctrl+C.'
    while (-not $server.WaitForExit(500)) {}
    if ($server.ExitCode -ne 0) { throw 'Administrator demo failed to start or stopped unexpectedly.' }
} finally {
    if (-not $server.HasExited) { $server.Kill() }
    $server.Dispose()
}
