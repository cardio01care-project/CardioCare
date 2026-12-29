[CmdletBinding()]
param(
    [Parameter(Mandatory)][switch]$RunDisposable,
    [Parameter(Mandatory)][string]$User,
    [ValidateRange(1, 65535)][int]$Port = 5432
)
$ErrorActionPreference = 'Stop'
if (-not $RunDisposable) { throw 'Explicit -RunDisposable is required.' }
$psql = (Get-Command psql -CommandType Application -ErrorAction Stop).Source
$listeners = @(Get-NetTCPConnection -State Listen -LocalPort $Port |
    Where-Object LocalAddress -In @('127.0.0.1', '0.0.0.0', '::'))
if ($listeners.Count -eq 0) { throw 'No native loopback PostgreSQL listener verified.' }
foreach ($listener in $listeners) {
    $server = Get-Process -Id $listener.OwningProcess
    if ($server.ProcessName -ne 'postgres' -or -not $server.Path) {
        throw 'Listener is not a verified native PostgreSQL process.'
    }
}
$database = 'cardio_t04g_' + [guid]::NewGuid().ToString('N')
$admin = Split-Path $PSScriptRoot -Parent
$preview = Get-Content -Raw -LiteralPath (Join-Path $admin 'preview_test_auth_user_purge.sql')
$purge = Get-Content -Raw -LiteralPath (Join-Path $admin 'purge_test_auth_users.sql')
$fixtures = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'fixtures_t04g.sql')
$slot = 'ARRAY[]::uuid[]'
foreach ($script in @($preview, $purge)) {
    if ([regex]::Matches($script, [regex]::Escape($slot)).Count -ne 1) {
        throw 'Each original script must have exactly one empty allowlist.'
    }
}
function Invoke-Sql([string]$Sql, [string]$DatabaseName = $database) {
    $PSNativeCommandUseErrorActionPreference = $false
    $options = @('-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose',
        '-h', '127.0.0.1', '-p', "$Port", '-U', $User, '-d', $DatabaseName, '-f', '-')
    $output = @($Sql | & $psql @options 2>&1)
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Text = $output -join [Environment]::NewLine }
}
function Require-Success($Result) {
    if ($Result.ExitCode -ne 0) { throw $Result.Text }
    $Result.Text
}
function Get-Id([int]$Number) {
    '00000000-0000-4000-8000-0000000000' + $Number.ToString('00')
}
function Set-Allowlist([string]$Sql, [int[]]$Numbers) {
    if ($Numbers.Count -eq 0) { return $Sql }
    $items = @($Numbers | ForEach-Object { "'$(Get-Id $_)'::uuid" })
    $Sql.Replace($slot, 'ARRAY[' + ($items -join ',') + ']')
}
$tables = @(
    'auth.users', 'public.account_roles', 'public.measurements', 'public.alerts',
    'public.symptoms', 'private.recovery_keys', 'private.medical_sync_counters',
    'private.autonomous_patient_enrollment', 'private.pending_secretaries',
    'private.doctor_patients', 'private.doctor_secretaries', 'private.patient_onboarding',
    'private.patient_onboarding_credentials', 'private.patient_creation_staging'
)
function Get-Snapshot([int[]]$Omit = @()) {
    $selects = foreach ($table in $tables) {
        $filter = ''
        if ($Omit.Count -gt 0 -and $table -in @('auth.users', 'public.account_roles')) {
            $column = if ($table -eq 'auth.users') { 'id' } else { 'user_id' }
            $items = @($Omit | ForEach-Object { "'$(Get-Id $_)'::uuid" })
            $filter = "WHERE r.$column NOT IN ($($items -join ','))"
        }
        "SELECT '$table', coalesce(jsonb_agg(to_jsonb(r) ORDER BY to_jsonb(r)), '[]'::jsonb) FROM $table r $filter"
    }
    Require-Success (Invoke-Sql (($selects -join ' UNION ALL ') + ' ORDER BY 1;'))
}
$results = [System.Collections.Generic.List[bool]]::new()
function Check-Scenario([string]$Name, [scriptblock]$Body) {
    try {
        & $Body
        $results.Add($true)
        Write-Output "PASS $Name"
    } catch {
        $results.Add($false)
        Write-Output "FAIL $Name : $($_.Exception.Message)"
    }
}
function Test-Preview([string]$Name, [int[]]$Numbers, [bool]$Eligible, [string]$Detail) {
    Check-Scenario $Name {
        $before = Get-Snapshot
        $output = Require-Success (Invoke-Sql (Set-Allowlist $preview $Numbers))
        $column = if ($Eligible) { '\|t\|' } else { '\|f\|' }
        if ($output -notmatch $column -or $output -notmatch [regex]::Escape($Detail)) {
            throw "Unexpected preview: $output"
        }
        if (-not $Eligible -and $output -match '\|t\|') { throw 'Unexpected eligible row.' }
        if ((Get-Snapshot) -cne $before) { throw 'Preview changed persisted rows.' }
    }
}
function Test-Refusal([string]$Name, [int[]]$Numbers, [string]$Detail, [string]$Sql = $purge) {
    Check-Scenario $Name {
        $before = Get-Snapshot
        $result = Invoke-Sql (Set-Allowlist $Sql $Numbers)
        if ($result.ExitCode -eq 0 -or $result.Text -notmatch [regex]::Escape($Detail)) {
            throw "Unexpected purge result ($($result.ExitCode)): $($result.Text)"
        }
        if ((Get-Snapshot) -cne $before) { throw 'Refusal changed persisted rows.' }
    }
}
function Test-Success([string]$Name, [int[]]$Numbers) {
    Check-Scenario $Name {
        $expected = Get-Snapshot -Omit $Numbers
        Require-Success (Invoke-Sql (Set-Allowlist $purge $Numbers)) | Out-Null
        if ((Get-Snapshot) -cne $expected) { throw 'Unexpected surviving or removed rows.' }
    }
}

$local = Require-Success (Invoke-Sql "SELECT inet_server_addr() = inet '127.0.0.1';" 'postgres')
if ($local -ne 't') { throw 'Maintenance connection is not IPv4 loopback.' }
Require-Success (Invoke-Sql "CREATE DATABASE $database TEMPLATE template0;" 'postgres') | Out-Null
$identity = Require-Success (Invoke-Sql 'SELECT current_database(), inet_server_addr();')
if ($identity -cne "$database|127.0.0.1") { throw 'Unexpected disposable database identity.' }
Write-Output "Disposable database: $database"
Require-Success (Invoke-Sql (@('BEGIN;', $fixtures, 'COMMIT;') -join [Environment]::NewLine)) | Out-Null

Test-Preview 'preview empty' @() $false 'Liste blanche vide'
Test-Preview 'preview missing' @(99) $false 'Compte Auth inexistant'
Test-Preview 'preview eligible' @(1) $true 'SUPPRESSION ÉLIGIBLE'
Test-Preview 'preview active' @(2) $false 'Historique insuffisant'
Test-Preview 'preview confirmed email' @(3) $false 'Historique insuffisant'
Test-Preview 'preview sign-in' @(4) $false 'Historique insuffisant'
Test-Preview 'preview onboarding' @(9) $false 'private.patient_onboarding'
Test-Preview 'preview staging' @(12) $false 'private.patient_creation_staging'
Test-Preview 'preview medical' @(5) $false 'public.measurements'
Test-Preview 'preview inactive association' @(8) $false 'private.doctor_patients'

Test-Refusal 'purge empty' @() 'liste vide'
Test-Refusal 'purge missing' @(99) 'Compte Auth inexistant'
Test-Refusal 'purge measurements' @(5) 'public.measurements'
Test-Refusal 'purge alerts' @(6) 'public.alerts'
Test-Refusal 'purge symptoms' @(7) 'public.symptoms'
Test-Refusal 'purge inactive doctor_patients' @(8) 'private.doctor_patients'
Test-Refusal 'purge inactive doctor_secretaries' @(10) 'private.doctor_secretaries'
Test-Refusal 'purge onboarding' @(9) 'private.patient_onboarding'
Test-Refusal 'purge credentials' @(11) 'private.patient_onboarding_credentials'
Test-Refusal 'purge staging' @(12) 'private.patient_creation_staging'
Test-Refusal 'mixed lot preserves both accounts' @(13, 5) 'public.measurements'

$anchor = '  DELETE FROM auth.users WHERE id = ANY(ids);'
if ([regex]::Matches($purge, [regex]::Escape($anchor)).Count -ne 1) {
    throw 'Cannot inject a test failure at the expected statement.'
}
$injected = $purge.Replace($anchor, "  RAISE EXCEPTION 'T04G injected after role removal';")
Test-Refusal 'injected failure rolls back prior role removal' @(13) 'T04G injected after role removal' $injected

Test-Success 'single purge preserves all other rows' @(1)
Test-Success 'two eligible accounts purged atomically' @(14, 15)

Require-Success (Invoke-Sql @'
CREATE SCHEMA t04g_probe;
CREATE TABLE t04g_probe.unclassified (user_id uuid REFERENCES auth.users(id));
INSERT INTO t04g_probe.unclassified VALUES ('00000000-0000-4000-8000-000000000016');
'@) | Out-Null
$probeSql = 'SELECT user_id FROM t04g_probe.unclassified ORDER BY user_id;'
$probeBefore = Require-Success (Invoke-Sql $probeSql)
Test-Preview 'preview unknown foreign key' @(16) $false 'CONTRAINTE NON IDENTIFIÉE'
Test-Refusal 'purge unknown foreign key' @(16) 't04g_probe.unclassified'
Check-Scenario 'unknown reference and target remain intact' {
    if ((Require-Success (Invoke-Sql $probeSql)) -cne $probeBefore -or
        $probeBefore -cne (Get-Id 16)) { throw 'Unknown reference changed.' }
    $count = Require-Success (Invoke-Sql "SELECT count(*) FROM auth.users WHERE id = '$(Get-Id 16)';")
    if ($count -ne '1') { throw 'Referenced account disappeared.' }
}
Check-Scenario 'foreign keys remain validated and enabled' {
    $count = Require-Success (Invoke-Sql @'
SELECT count(*) FROM pg_constraint
WHERE contype = 'f' AND (NOT convalidated OR
  EXISTS (SELECT 1 FROM pg_trigger WHERE tgconstraint = pg_constraint.oid AND tgenabled = 'D'));
'@)
    if ($count -ne '0') { throw 'An invalidated FK or disabled FK trigger exists.' }
}

$passed = @($results | Where-Object { $_ }).Count
$failed = @($results | Where-Object { -not $_ }).Count
Write-Output "TOTAL PASS=$passed FAIL=$failed DATABASE=$database"
if ($failed -gt 0) { exit 1 }
