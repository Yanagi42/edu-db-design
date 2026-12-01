# Windows-only real MySQL 8 verifier; deliberately never connects to an existing service.
[CmdletBinding()]
param(
    [string]$MySqlBin = '',
    [switch]$IncludeOtherMembers,
    [switch]$IncludeOptimization,
    [switch]$RequireAll
)
$ErrorActionPreference='Stop'
$e=Split-Path $PSScriptRoot -Parent
$root=Split-Path $e -Parent
$results=Join-Path $e 'results'
$packageSql=Join-Path $e '交付汇总/sql'
$d=@(Get-ChildItem -LiteralPath $root -Directory | Where-Object {$_.Name -like 'D_*'})
if($d.Count -gt 1){throw 'Multiple member D directories; select a single source of truth before verification.'}
$dReady=$d.Count -eq 1
if($dReady){
    foreach($n in '05_thesis_eval_ddl.sql','05_thesis_eval_seed.sql','05_thesis_eval_test.sql'){
        if(!(Test-Path -LiteralPath (Join-Path $d[0].FullName "sql/$n") -PathType Leaf)){throw "Incomplete member D SQL: $n"}
    }
}
if($RequireAll){
    $IncludeOtherMembers=$true
    $IncludeOptimization=$true
    if(!$dReady){throw 'Full verification requires the member D SQL and a complete five-member package.'}
    if(!(Test-Path -LiteralPath (Join-Path $packageSql '00_import_all.sql') -PathType Leaf)){throw 'Run build_delivery.ps1 -RequireAll before full verification.'}
}
$dTestVerified=$false
$fullPackageVerified=$false
$packageManifestHash=$null
New-Item -ItemType Directory -Force -Path $results | Out-Null
if (!$MySqlBin) { $MySqlBin=Split-Path (Get-Command mysqld.exe -ErrorAction Stop).Source -Parent }
$server=Join-Path $MySqlBin 'mysqld.exe'
$client=Join-Path $MySqlBin 'mysql.exe'
if (!(Test-Path -LiteralPath $server) -or !(Test-Path -LiteralPath $client)) { throw 'MySQL 8 server and client are required' }
$version=(& $server --version | Out-String).Trim()
if ($version -notmatch 'Ver 8\.') { throw "Expected MySQL 8, found $version" }
$runId=[Guid]::NewGuid().ToString('N')
$tempRoot=[IO.Path]::GetTempPath()
$temp=Join-Path $tempRoot "edu-es-test-$runId"
$dataDir=Join-Path $temp 'data'
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$mem="ES_VERIFY_$runId"
$mysqlArgs=@('--no-defaults','--protocol=MEMORY',"--shared-memory-base-name=$mem",'-uroot','--default-character-set=utf8mb4','--batch','--raw')
$record=[System.Collections.Generic.List[object]]::new()
$utf8=[Text.UTF8Encoding]::new($false)
$serverProc=$null
$started=$false
$successful=$false
function Sql-Path([string]$Letter,[string]$Name) {
    $member=@(Get-ChildItem -LiteralPath $root -Directory | Where-Object {$_.Name -like "${Letter}_*"})
    if($member.Count -ne 1){throw "Missing or ambiguous member: $Letter"}
    $p=Join-Path $member[0].FullName "sql/$Name"
    if(!(Test-Path -LiteralPath $p -PathType Leaf)){throw "Missing $p"}
    $p
}
function Canonical-SqlHash([string]$Path) {
    $normalized=[IO.File]::ReadAllText($Path,[Text.UTF8Encoding]::new($false,$true)).Replace("`r`n","`n").Replace("`r","`n")
    $sha=[Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($normalized)))).Replace('-','') }
    finally { $sha.Dispose() }
}
function Invoke-Step([string]$Suite,[string]$Sql,[string]$OutputName='', [int]$ExpectedPass=-1,[string]$WorkingDir=$root) {
    $name=[IO.Path]::GetFileName($Sql)
    $out=Join-Path $temp 'stdout.tsv'; $err=Join-Path $temp 'stderr.txt'
    $proc=Start-Process -FilePath $client -ArgumentList $mysqlArgs -WorkingDirectory $WorkingDir -RedirectStandardInput $Sql -RedirectStandardOutput $out -RedirectStandardError $err -WindowStyle Hidden -Wait -PassThru
    $actualPass=@(Get-Content -LiteralPath $out -Encoding UTF8 | Where-Object {$_ -match "`tPASS(`t|$)"}).Count
    $detail=[IO.File]::ReadAllText($err,$utf8)
    if ($OutputName) { Copy-Item -LiteralPath $out -Destination (Join-Path $results $OutputName) -Force }
    # SOURCE may report SQL errors on stderr without the same behavior as an ordinary batch.
    $ok=$proc.ExitCode -eq 0 -and ($detail -notmatch '(?m)^ERROR\s+\d+') -and ($ExpectedPass -lt 0 -or $actualPass -eq $ExpectedPass)
    $record.Add([pscustomobject]@{suite=$Suite;script=$name;exit_code=$proc.ExitCode;pass_rows=$actualPass;expected_pass=$ExpectedPass;ok=$ok;stderr=$detail})
    Write-Host "$Suite / $name : exit=$($proc.ExitCode), PASS rows=$actualPass"
    if (!$ok) { throw "Failed: $Suite/$name. $detail" }
}
function Reset-TestDb([string]$Suite) {
    # This isolated random shared-memory server was created by this script, never the user's existing instance.
    $reset=Join-Path $temp 'reset_test_database.sql'
    [IO.File]::WriteAllText($reset,'DROP DATABASE IF EXISTS edu_system;',$utf8)
    Invoke-Step $Suite $reset
}
function Init-A([string]$Suite) {
    foreach($n in '01_base_ddl.sql','01_base_seed.sql','02_course_ddl.sql','02_course_seed.sql') { Invoke-Step $Suite (Sql-Path 'A' $n) }
}
function Init-Mit([string]$Suite,[string]$Letter,[string]$Prefix) {
    Invoke-Step $Suite (Sql-Path $Letter "${Prefix}_ddl.sql")
    Invoke-Step $Suite (Sql-Path $Letter "${Prefix}_seed.sql")
}
try {
    $init=Start-Process -FilePath $server -ArgumentList @('--no-defaults','--initialize-insecure',"--datadir=`"$dataDir`"",'--console') -RedirectStandardOutput (Join-Path $temp 'init.out') -RedirectStandardError (Join-Path $temp 'init.err') -WindowStyle Hidden -PassThru -Wait
    if($init.ExitCode -ne 0){throw "Initialization failed: $(Get-Content -LiteralPath (Join-Path $temp 'init.err') -Raw)"}
    $serverProc=Start-Process -FilePath $server -ArgumentList @('--no-defaults',"--datadir=`"$dataDir`"",'--skip-networking','--shared-memory',"--shared-memory-base-name=$mem",'--mysqlx=OFF',"--log-error=`"$(Join-Path $temp 'server.err')`"") -WindowStyle Hidden -PassThru
    for($i=0;$i -lt 40;$i++) {
        $ready=Start-Process -FilePath $client -ArgumentList ($mysqlArgs+@('-e','"SELECT VERSION()"')) -RedirectStandardOutput (Join-Path $temp 'ready.out') -RedirectStandardError (Join-Path $temp 'ready.err') -WindowStyle Hidden -PassThru -Wait
        if($ready.ExitCode -eq 0){$started=$true;break}
        Start-Sleep -Seconds 1
    }
    if(!$started){throw "Isolated server did not start: $(Get-Content -LiteralPath (Join-Path $temp 'server.err') -Raw)"}

    $s='E-core'; Reset-TestDb $s; Init-A $s; Init-Mit $s 'E' '06_status_teacher'
    Invoke-Step $s (Sql-Path 'E' '06_status_teacher_test.sql') '06_status_teacher_core_only.tsv' 29
    $s='E-integrated'; Reset-TestDb $s; Init-A $s; Init-Mit $s 'B' '03_score'; Init-Mit $s 'C' '04_exam_room'
    if($dReady){ Init-Mit $s 'D' '05_thesis_eval' }
    Invoke-Step $s (Sql-Path 'E' '06_status_teacher_ddl.sql')
    Invoke-Step $s (Sql-Path 'E' '06_status_teacher_integration.sql')
    Invoke-Step $s (Sql-Path 'E' '06_status_teacher_seed.sql')
    Invoke-Step $s (Sql-Path 'E' '06_status_teacher_test.sql') '06_status_teacher_test.tsv' 29
    Invoke-Step $s (Sql-Path 'E' '06_status_teacher_integration_test.sql') '06_status_teacher_integration_test.tsv' 14

    if($IncludeOtherMembers){
        $s='A-test'; Reset-TestDb $s; Init-A $s
        Invoke-Step $s (Sql-Path 'A' '02_course_test.sql') '02_course_reverify.tsv'
        $s='B-test'; Reset-TestDb $s; Init-A $s; Init-Mit $s 'B' '03_score'
        Invoke-Step $s (Sql-Path 'B' '03_score_test.sql') '03_score_reverify.tsv'
        $s='C-test'; Reset-TestDb $s; Init-A $s; Init-Mit $s 'C' '04_exam_room'
        Invoke-Step $s (Sql-Path 'C' '04_exam_room_test.sql') '04_exam_room_reverify.tsv' 90
        # Run the D test against its independent declared baseline rather than counting a missing test as a pass.
        if($dReady){
            $s='D-test'; Reset-TestDb $s; Init-A $s; Init-Mit $s 'D' '05_thesis_eval'; Invoke-Step $s (Sql-Path 'D' '05_thesis_eval_test.sql') '05_thesis_eval_reverify.tsv' 48
            $dTestVerified=$true
        }
    }
    if(Test-Path -LiteralPath (Join-Path $packageSql '00_import_available.sql')) {
        $s='package'; Reset-TestDb $s
        $manifestPath=Join-Path (Split-Path $packageSql -Parent) 'SQL_manifest.csv'
        if(!(Test-Path -LiteralPath $manifestPath -PathType Leaf)){throw 'Package manifest is missing; rebuild the delivery.'}
        $manifest=@(Import-Csv -LiteralPath $manifestPath)
        if($manifest.Count -ne $(if($dReady){20}else{17})){throw 'Package SQL manifest count does not match the actual source baseline.'}
        foreach($row in $manifest){
            if($row.member -notmatch '^[ABCDE]$' -or $row.filename -notmatch '^\d{2}_[A-Za-z0-9_]+\.sql$'){throw 'Invalid SQL manifest entry.'}
            if((Canonical-SqlHash (Sql-Path $row.member $row.filename)) -ne $row.sha256_lf -or (Canonical-SqlHash (Join-Path $packageSql $row.filename)) -ne $row.sha256_lf){throw "Package SQL content is stale or mismatched: $($row.filename)"}
        }
        $packageManifestHash=(Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash
        $entry=if($IncludeOptimization -and $dReady){'00_import_all.sql'}elseif($IncludeOptimization){'00_import_available_with_07.sql'}else{'00_import_available.sql'}
        if($entry -eq '00_import_all.sql'){
            $expectedSources=@('01_base_ddl.sql','01_base_seed.sql','02_course_ddl.sql','02_course_seed.sql','03_score_ddl.sql','03_score_seed.sql','04_exam_room_ddl.sql','04_exam_room_seed.sql','05_thesis_eval_ddl.sql','05_thesis_eval_seed.sql','06_status_teacher_ddl.sql','06_status_teacher_integration.sql','06_status_teacher_seed.sql','07_opt_rbac.sql')
            $sourceLines=@(Get-Content -LiteralPath (Join-Path $packageSql $entry) -Encoding UTF8 | ForEach-Object {if($_ -match '^\s*SOURCE\s+([^;]+);\s*$'){$Matches[1]}})
            if(($sourceLines -join '|') -ne ($expectedSources -join '|')){throw 'The complete import entry does not match the required 01-07 source order.'}
        }
        Invoke-Step $s (Join-Path $packageSql $entry) '00_package_reverify.tsv' -1 $packageSql
        $probe=Join-Path $temp 'probe_package.sql'
        $probeSql=@'
USE edu_system;
SELECT COUNT(*) AS student_count FROM student;
SELECT COUNT(*) AS score_count FROM score;
SELECT COUNT(*) AS exam_count FROM exam;
SELECT COUNT(*) AS E_requests FROM es_status_request;
SELECT * FROM v_es_class_count_audit;
DELIMITER $$
CREATE PROCEDURE sp_es_verify_package()
BEGIN
  IF (SELECT COUNT(*) FROM student)<>80 OR (SELECT COUNT(*) FROM score)<>121
    OR (SELECT COUNT(*) FROM exam)<>8 OR (SELECT COUNT(*) FROM es_status_request)<>2
    OR (SELECT COUNT(*) FROM es_teacher_request)<>1 OR (SELECT COUNT(*) FROM v_es_class_count_audit)<>8
    OR EXISTS(SELECT 1 FROM v_es_class_count_audit WHERE is_consistent<>1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_PACKAGE: Seed counts or class audit mismatch';
  END IF;
  SELECT 'ES_PACKAGE_BASELINE' AS test_case,'PASS' AS result;
END$$
CALL sp_es_verify_package()$$
DROP PROCEDURE sp_es_verify_package$$
DELIMITER ;
'@
        if($dReady){
            # Verify the actual 05 DDL's tables exist in the package, without inventing D's table names or seed counts.
            $ddlText=[IO.File]::ReadAllText((Sql-Path 'D' '05_thesis_eval_ddl.sql'),$utf8)
            $dTables=@([regex]::Matches($ddlText,'(?im)^\s*CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:(?:`?[A-Za-z0-9_]+`?)\.)?`?([A-Za-z0-9_]+)`?\s*\(') | ForEach-Object {$_.Groups[1].Value} | Sort-Object -Unique)
            $expectedDTables=@('eval_indicator','eval_score_detail','eval_submission','eval_task','thesis_advisor_change','thesis_process_doc','thesis_selection','thesis_title_change','thesis_topic','thesis_topic_major')
            if(($dTables -join '|') -ne ($expectedDTables -join '|')){throw 'The actual 05 DDL no longer matches the audited ten-table D model.'}
            foreach($table in $dTables){$probeSql+="`n"+('SELECT ''{0}'' AS D_table, COUNT(*) AS seeded_rows FROM `{0}`;' -f $table)}
            $probeSql+="`n"+@'
DELIMITER $$
CREATE PROCEDURE sp_es_verify_package_d()
BEGIN
  IF (SELECT COUNT(*) FROM thesis_topic)<>14
    OR (SELECT COUNT(*) FROM thesis_selection WHERE graduation_year=2027 AND status='已选中')<>22
    OR (SELECT COUNT(*) FROM v_te_thesis_unselected WHERE enrollment_grade=2023)<>8
    OR (SELECT COUNT(*) FROM eval_task)<>1 OR (SELECT COUNT(*) FROM eval_indicator)<>3
    OR (SELECT COUNT(*) FROM eval_submission)<>71 OR (SELECT COUNT(*) FROM eval_score_detail)<>213
    OR (SELECT COUNT(*) FROM v_te_eval_teacher_result WHERE term_id='2026-1' AND sample_count>0)<>12 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_PACKAGE_D: 05 seed counts or D query baseline mismatch';
  END IF;
  SELECT 'ES_PACKAGE_D_SCHEMA_AND_SEED' AS test_case,'PASS' AS result;
END$$
CALL sp_es_verify_package_d()$$
DROP PROCEDURE sp_es_verify_package_d$$
DELIMITER ;
'@
        }
        [IO.File]::WriteAllText($probe,$probeSql,$utf8)
        Invoke-Step $s $probe '00_package_probe.tsv' $(if($dReady){2}else{1})
        $fullPackageVerified=$entry -eq '00_import_all.sql' -and $dTestVerified -and $IncludeOtherMembers -and $IncludeOptimization
    }
    if($RequireAll -and !$fullPackageVerified){throw 'The five-member independent tests and complete 01-07 import did not all run.'}
    $successful=$true
} finally {
    if($started){
        # Gracefully stop only the isolated instance identified by the unique memory name.
        $null=Start-Process -FilePath $client -ArgumentList ($mysqlArgs+@('-e','SHUTDOWN')) -WindowStyle Hidden -Wait -PassThru
    }
    if($null -ne $serverProc){
        $serverProc.Refresh(); if(!$serverProc.HasExited){$null=$serverProc.WaitForExit(15000)}
    }
    $dPresent=@(Get-ChildItem -LiteralPath $root -Directory | Where-Object {$_.Name -like 'D_*'}).Count -eq 1
    [pscustomobject]@{mysql_version=$version;date=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss K');isolated_networking='Windows shared memory; TCP disabled';successful=$successful;d_directory_present=$dPresent;d_test_verified=$dTestVerified;complete_package_verified=$fullPackageVerified;package_manifest_sha256=$packageManifestHash;other_members_reverified=[bool]$IncludeOtherMembers;optimization_requested=[bool]$IncludeOptimization;steps=$record} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $results 'verification_summary.json') -Encoding UTF8
    if(Test-Path -LiteralPath (Join-Path $temp 'server.err')) { Copy-Item -LiteralPath (Join-Path $temp 'server.err') -Destination (Join-Path $results 'mysql_server.txt') -Force }
    $actual=(Resolve-Path -LiteralPath $temp).Path
    $expected=[IO.Path]::GetFullPath($temp)
    if($actual -eq $expected -and (Split-Path $actual -Leaf) -eq "edu-es-test-$runId" -and ($null -eq $serverProc -or $serverProc.HasExited)) { Remove-Item -LiteralPath $actual -Recurse -Force }
    else { Write-Warning "Temporary verification directory retained: $actual" }
}
if($successful){Write-Host 'All selected verification suites completed.'}
