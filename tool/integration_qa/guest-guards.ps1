$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
$handler = [System.Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$handler.UseCookies = $false
$client = [System.Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds(15)
$paths = @(
    '/api/users/me', '/api/bookings', '/api/tickets',
    '/api/staff/events', '/api/staff/events/2', '/api/staff/events/2/stats',
    '/api/staff/events/2/tickets', '/api/organizer/wallet',
    '/api/organizer/withdrawals',
    '/api/organizer/withdrawals/operations/00000000-0000-4000-8000-000000000001',
    '/api/notifications'
)
try {
    $results = foreach ($path in $paths) {
        $response = $client.GetAsync('http://127.0.0.1:8080' + $path).GetAwaiter().GetResult()
        try {
            [PSCustomObject]@{ method = 'GET'; path = $path; status = [int]$response.StatusCode; pass = ([int]$response.StatusCode -eq 401) }
        } finally { $response.Dispose() }
    }
    $results | ConvertTo-Json | Set-Content -Encoding UTF8 build/integration-qa/guest-guards.json
    $results | Format-Table -AutoSize
    if (@($results | Where-Object { -not $_.pass }).Count -gt 0) { throw 'Unexpected unauthenticated guard status' }
} finally { $client.Dispose(); $handler.Dispose() }
