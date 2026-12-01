# Generate an integrated delivery from the current repository. Only writes below E.
[CmdletBinding()]
param([switch]$RequireAll)
$ErrorActionPreference = 'Stop'
$e = Split-Path $PSScriptRoot -Parent
$root = Split-Path $e -Parent
$dest = Join-Path $e '交付汇总'
$sqlDir = Join-Path $dest 'sql'
New-Item -ItemType Directory -Force -Path $dest,$sqlDir | Out-Null
$utf8 = [System.Text.UTF8Encoding]::new($false)
function Write-Utf8([string]$Path,[string]$Text) { [IO.File]::WriteAllText($Path,$Text,$utf8) }
function Get-CanonicalSqlHash([string]$Path) {
    # Git may check out the same SQL using CRLF or LF. Hash the UTF-8 LF content independently of that choice.
    $normalized=[IO.File]::ReadAllText($Path,[Text.UTF8Encoding]::new($false,$true)).Replace("`r`n","`n").Replace("`r","`n")
    $sha=[Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($normalized)))).Replace('-','') }
    finally { $sha.Dispose() }
}
function Member-Dir([string]$Letter) {
    $m = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -like "${Letter}_*" })
    if ($m.Count -gt 1) { throw "More than one directory for member $Letter" }
    if ($m.Count -eq 1) { return $m[0] }
}
function Find-Doc($Member,[string]$Stage) {
    if ($null -eq $Member) { return }
    $path=Join-Path $Member.FullName 'docs'
    if (!(Test-Path -LiteralPath $path)) { return }
    $files = @(Get-ChildItem -LiteralPath $path -File -Filter "$Stage`_*.md")
    if ($files.Count -gt 1) { throw "Multiple stage $Stage docs in $($Member.Name)" }
    if ($files.Count -eq 1) { return $files[0] }
}
$members = [ordered]@{}
foreach ($letter in 'A','B','C','D','E') { $members[$letter] = Member-Dir $letter }
foreach ($letter in 'A','B','C','E') { if ($null -eq $members[$letter]) { throw "Missing member $letter" } }
$dNames = @('05_thesis_eval_ddl.sql','05_thesis_eval_seed.sql','05_thesis_eval_test.sql')
$dReady = $null -ne $members['D']
if ($dReady) {
    foreach ($name in $dNames) { if (!(Test-Path -LiteralPath (Join-Path $members['D'].FullName "sql/$name"))) { $dReady=$false } }
    foreach ($stage in '01','02','03') { if ($null -eq (Find-Doc $members['D'] $stage)) { $dReady=$false } }
}
$dErFragment=Join-Path $e 'docs/global_er_D.txt'
if ($RequireAll -and !$dReady) { throw 'Final delivery requires all five members, including all three 05 SQL files and the three D stage documents.' }
if ($RequireAll) {
    foreach ($letter in 'A','B','C','D','E') {
        foreach ($stage in '01','02','03') {
            if ($null -eq (Find-Doc $members[$letter] $stage)) { throw "Final delivery is missing member ${letter}'s stage $stage document." }
        }
    }
}
if ($dReady -and !(Test-Path -LiteralPath $dErFragment -PathType Leaf)) { throw 'Review D documentation and its DDL, then supply the audited global_er_D.txt relationship fragment before building the complete package.' }
$status = if ($dReady) { 'A/B/C/D/E 五个成员的三阶段文档及 01–07 脚本均已收齐；验收以本次真实复验记录为准。' } else { '当前汇总范围为 A/B/C/E；终期完整导入与验收须以全部成员文件为前提。' }
$dDocStatus=if($dReady){'已收齐'}else{'不在当前基线'}
$dSqlStatus=if($dReady){'05'}else{'不在当前基线'}
$dRemarks=if($dReady){'依据 D 原始文档和 05 脚本复验'}else{'不计入当前验收范围'}
$dInterface=if($dReady){'D 提供 05（毕设和评教）'}else{'D 的 05 不在当前基线'}
$entryInstructions=if($dReady){'进入后执行 `SOURCE 00_import_all.sql;`，按 01–07 顺序完整导入；仅需不含优化的基线时执行 `SOURCE 00_import_available.sql;`。'}else{'进入后执行 `SOURCE 00_import_available.sql;`。需要含 07 时改用 `SOURCE 00_import_available_with_07.sql;`；当前不是完整交付入口。'}
$dTestInstructions=if($dReady){'D 使用 `05_thesis_eval_test.sql`，按其原始说明在独立基线上执行。'}else{'未包含在当前基线的模块不计入复验结果。'}
$baseline = [System.Collections.Generic.List[string]]::new()
$manifest = [System.Collections.Generic.List[object]]::new()
function Copy-Sql([string]$Letter,[string]$Name,[string]$Kind) {
    $src = Join-Path $members[$Letter].FullName "sql/$Name"
    if (!(Test-Path -LiteralPath $src -PathType Leaf)) { throw "Missing SQL: $src" }
    $target = Join-Path $sqlDir $Name
    Copy-Item -LiteralPath $src -Destination $target -Force
    $sourceHash=(Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $sourceHash) { throw "Copy hash mismatch: $Name" }
    $canonicalHash=Get-CanonicalSqlHash $src
    if ((Get-CanonicalSqlHash $target) -ne $canonicalHash) { throw "Canonical SQL hash mismatch: $Name" }
    $manifest.Add([pscustomobject]@{member=$Letter; filename=$Name; kind=$Kind; source="$($members[$Letter].Name)/sql/$Name"; sha256_lf=$canonicalHash})
    if ($Kind -eq 'baseline') { $baseline.Add($Name) }
}
foreach ($n in '01_base_ddl.sql','01_base_seed.sql','02_course_ddl.sql','02_course_seed.sql') { Copy-Sql 'A' $n 'baseline' }
Copy-Sql 'A' '02_course_test.sql' 'test-independent'
foreach ($letter in 'B','C') {
    $prefix=if($letter -eq 'B'){'03_score'}else{'04_exam_room'}
    Copy-Sql $letter "${prefix}_ddl.sql" 'baseline'
    Copy-Sql $letter "${prefix}_seed.sql" 'baseline'
    Copy-Sql $letter "${prefix}_test.sql" 'test-independent'
}
if ($dReady) { Copy-Sql 'D' $dNames[0] 'baseline'; Copy-Sql 'D' $dNames[1] 'baseline'; Copy-Sql 'D' $dNames[2] 'test-independent' }
foreach ($n in '06_status_teacher_ddl.sql','06_status_teacher_integration.sql','06_status_teacher_seed.sql') { Copy-Sql 'E' $n 'baseline' }
Copy-Sql 'E' '06_status_teacher_test.sql' 'test-independent'
Copy-Sql 'E' '06_status_teacher_integration_test.sql' 'test-after-E'
Copy-Sql 'A' '07_opt_rbac.sql' 'optional-optimization-test'
$manifestPath=Join-Path $dest 'SQL_manifest.csv'
$manifest | Export-Csv -LiteralPath $manifestPath -NoTypeInformation -Encoding UTF8
$summaryPath=Join-Path $e 'results/verification_summary.json'
$verificationNote='本次脚本内容的完整实测状态以独立 MySQL 复验记录为准。'
if(Test-Path -LiteralPath $summaryPath -PathType Leaf){
    $verification=Get-Content -LiteralPath $summaryPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $sameManifest=$verification.package_manifest_sha256 -eq (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash
    if($dReady -and $sameManifest -and $verification.successful -and $verification.complete_package_verified -and $verification.d_test_verified){
        $status='A/B/C/D/E 五人材料齐备，01–07 完整导入与五人独立复验均已通过。'
        $verificationNote="完整包复验时间：$($verification.date)；$($verification.mysql_version)。复验的 manifest 与本次交付一致，原始输出见 results/。"
    }elseif(!$dReady -and $sameManifest -and $verification.successful){
        $verificationNote="当前可用基线复验通过（$($verification.date)），不等同于五人终期整包验收。"
    }
}

$entry = "-- 从本 sql 目录启动 MySQL 8 客户端；仅用于新建课设测试库。`n-- $status`n" + (($baseline | ForEach-Object {"SOURCE $_;"}) -join "`n") + "`n"
Write-Utf8 (Join-Path $sqlDir '00_import_available.sql') $entry
Write-Utf8 (Join-Path $sqlDir '00_import_available_with_07.sql') ($entry+"SOURCE 07_opt_rbac.sql;`n")
if ($dReady) { Write-Utf8 (Join-Path $sqlDir '00_import_all.sql') ($entry+"SOURCE 07_opt_rbac.sql;`n") }
elseif (Test-Path -LiteralPath (Join-Path $sqlDir '00_import_all.sql')) {
    # Avoid a stale all-module entry misleading users; overwrite with explicit failure rather than deleting files.
    Write-Utf8 (Join-Path $sqlDir '00_import_all.sql') "-- 当前不是完整五人交付，完整导入入口不可用。请使用 00_import_available.sql。`nSIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Full delivery incomplete';`n"
}
Write-Utf8 (Join-Path $sqlDir '00_test_E.sql') "-- 仅在独立、完整可用模块基线中执行一次。`nSOURCE 06_status_teacher_test.sql;`nSOURCE 06_status_teacher_integration_test.sql;`n"
$sqlReadme = @'
# SQL 可复现脚本包

__STATUS__

打包时每个文件按 SHA-256 与成员原脚本逐字节核对，未修改他人代码。`SQL_manifest.csv` 的 `sha256_lf` 保存规范化 UTF-8（无 BOM、LF 换行）内容哈希，避免 Git 跨平台转换换行符导致误报；07 是组长的加分项（包含大样本造数及清理）。

在**本 sql 目录**启动 MySQL 客户端：

```powershell
mysql -u root -p --default-character-set=utf8mb4
```

__ENTRY_INSTRUCTIONS__

每个成员的测试应在独立基线执行：A 的 `02_course_test.sql` 从 A 的 01/02 基线开始；B/C 各自使用 A 与对应模块基线；E 可以在全可用模块基线上执行 `SOURCE 00_test_E.sql;`。不要将测试脚本当作常规生产初始化。A 的测试会改动选课与排课、B 测试会审批更正，E 测试会批准学籍和师资异动。__D_TEST_INSTRUCTIONS__不要使用 `--force` 忽略错误。

Windows 用户亦可运行 E 的 `scripts/verify_local.ps1` 自动建立隔离的 MySQL 实例、执行验收与保存实际输出。
'@
Write-Utf8 (Join-Path $sqlDir 'README.md') ($sqlReadme.Replace('__STATUS__',$status).Replace('__ENTRY_INSTRUCTIONS__',$entryInstructions).Replace('__D_TEST_INSTRUCTIONS__',$dTestInstructions))

# 合稿只新增 E 文件；保留各组原文，将原有标题下移一级并注明来源。
function Nest-Markdown([string]$Text) {
    $fence = $false
    $lines = foreach ($line in ($Text -split "\r?\n")) {
        if ($line -match '^\s*(```|~~~)') { $fence = !$fence; $line; continue }
        if (!$fence -and $line -match '^(#{1,6})\s+(.*)$') { ('#' * [Math]::Min(6,$Matches[1].Length+2))+' '+$Matches[2] } else { $line }
    }
    return ($lines -join "`n")
}
$globalER = @'
## 全局概念 E-R（已交付实体）

共享实体只出现一次。以下为依据当前实际 DDL 核对的概念图，未列物理列；课程教师多对多经授课关系表达，成绩与有效修读、考试缓考与修读关联。课程至多关联一门直接先修，不把 A 的单一先修字段误绘为任意多前置课。

```mermaid
erDiagram
  学院 ||--o{ 专业 : 下设
  学院 ||--o{ 教师 : 聘任
  学院 ||--o{ 课程 : 开设
  专业 ||--o{ 行政班级 : 包含
  行政班级 ||--o{ 学生 : 归属
  课程 o|--o{ 课程 : 直接先修
  课程 ||--o{ 教学班 : 开设
  学期 ||--o{ 教学班 : 安排
  行政班级 o|--o{ 教学班 : 面向
  教学班 ||--o{ 授课关系 : 关联
  教师 ||--o{ 授课关系 : 担任
  教学班 ||--o{ 排课 : 安排
  教师 ||--o{ 排课 : 授课
  教室 ||--o{ 排课 : 使用
  排课 ||--o{ 调停课申请 : 变更
  教师 ||--o{ 调停课申请 : 发起申请
  学生 ||--o{ 修读记录 : 选退课
  教学班 ||--o{ 修读记录 : 包含
  学生 ||--o{ 免修免听申请 : 提交
  教学班 ||--o{ 免修免听申请 : 对应
  修读记录 ||--o| 课程成绩 : 对应
  课程成绩 ||--o{ 成绩修改申请 : 更正
  课程成绩 ||--o{ 查卷复核申请 : 复核
  教学班 ||--o| 考试 : 正考
  学期 ||--o{ 考试 : 归属
  教师 ||--o{ 考试 : 监考
  教室 ||--o{ 考试 : 举行
  修读记录 ||--o{ 缓考申请 : 申请
  考试 ||--o{ 缓考申请 : 对应
  学期 ||--o{ 教室借用申请 : 归属
  教室 ||--o{ 教室借用申请 : 使用
  学生 o|--o{ 教室借用申请 : 提交
  教师 o|--o{ 教室借用申请 : 提交
  学生 ||--o{ 学籍异动申请 : 申请
  行政班级 o|--o{ 学籍异动申请 : 目标班
  教师 ||--o{ 教师变更申请 : 申请
__D_ER_RELATIONSHIPS__
```

教室借用的学生/教师申请人二选一。学籍毕业资格、排课与占用、学分统计属于派生业务结果而非重复主表。__D_ER_NOTE__
'@
if($dReady){
    $dEdges=[IO.File]::ReadAllText($dErFragment,$utf8).TrimEnd()
    if([string]::IsNullOrWhiteSpace($dEdges) -or $dEdges -match '```|(?m)^\s*erDiagram'){throw 'D E-R fragment must contain only relationship/entity lines, without a Mermaid fence.'}
    $dErNote='毕设和评教部分依据 D 的实际关系模型及 05 DDL 校核，共含毕设 6 表和评教 4 表；限选专业与评分明细为多对多联系实体。毕设选题保留历史，一名学生每届至多有一条已选中关系；导师变更的新选题在终审通过前可空，且新选题外键唯一。评教通过修读记录与授课关系的复合外键关联学生、教学班、被评教师，不重复设置这些共享实体；教务员审核及发布以审计标识留痕，不另绘未经公共底座定义的实体或外键。'
}else{
    $dEdges=''
    $dErNote='全局图仅覆盖本次输入基线中的实体。'
}
$globalER=$globalER.Replace('__D_ER_RELATIONSHIPS__',$dEdges).Replace('__D_ER_NOTE__',$dErNote)
$names = [ordered]@{'01'='需求分析文档';'02'='系统设计文档';'03'='测试文档'}
foreach ($stage in $names.Keys) {
    $title=$names[$stage]
    $sb=[Text.StringBuilder]::new()
    [void]$sb.AppendLine("# $title（教务系统数据库）")
    [void]$sb.AppendLine("`n**范围：** 仅 MySQL 数据库，按组内分工汇总。 $status`n")
    [void]$sb.AppendLine('## 统一约定与联调边界')
    [void]$sb.AppendLine('数据库 edu_system，MySQL 8.0.16+，InnoDB / utf8mb4_0900_ai_ci；公共实体与时间口径由 A 定义，模块不修改他人原表结构。合稿保留各组原始论证及结果，以下各模块章节注明来源。')
    [void]$sb.AppendLine('跨模块争议：先修修读与及格的口径、历史学分、身份行隔离、进行中活动的异动处理、D 毕设完整毕业条件均须统一确认；不将文档中的理想安全模型当作已做账号隔离实测。课程测试会改变基线，验收各组宜用独立实例/基线。')
    if ($stage -eq '01') {[void]$sb.AppendLine($globalER)}
    if ($stage -eq '02') {[void]$sb.AppendLine("`n## 物理接口统一`n关系模式与数据字典按后续各组章节查阅。A 提供 01/02 及 07，B 提供 03，C 提供 04，$dInterface，E 提供 06 及 B/C 只读适配。完整文件名和原样复制哈希见 SQL_manifest.csv。")}
    if ($stage -eq '03') {[void]$sb.AppendLine("`n## 实测来源说明`n各模块原报告中的实测属于原成员；本机复验原始输出与实际测试范围以 results/verification_summary.json 为准。$verificationNote 测试与初始化区别说明见 sql/README.md。")}
    foreach ($letter in 'A','B','C','D','E') {
        [void]$sb.AppendLine("`n## 成员 $letter")
        $file=Find-Doc $members[$letter] $stage
        if ($null -eq $file) { [void]$sb.AppendLine('**待补齐：** 该成员此阶段文档尚未提供，不以推测内容代替。'); continue }
        [void]$sb.AppendLine("来源：$($members[$letter].Name)/docs/$($file.Name)`n")
        [void]$sb.AppendLine((Nest-Markdown ([IO.File]::ReadAllText($file.FullName,$utf8))))
    }
    Write-Utf8 (Join-Path $dest "${stage}_${title}.md") $sb.ToString()
}
$deliveryStatus = @'
# 全组交付检查

__STATUS__

__VERIFICATION_NOTE__

| 成员 | 需求/设计/测试 | SQL | 备注 |
|---|---|---|---|
| A | 已收齐 | 01、02、07 | 保留原文件；07 独立大样本测试 |
| B | 已收齐 | 03 | 保留原文件及接口审查 |
| C | 已收齐 | 04 | 保留原文件与实测 |
| D | __D_DOC__ | __D_SQL__ | __D_REMARKS__ |
| E | 已完成 | 06 | 独立模块与 B/C 适配、真实自动断言 |

三阶段合稿随成员文件重建。`SQL_manifest.csv` 逐份保存原始脚本规范化 UTF-8 LF SHA-256；生成时另做逐字节复制校验。本目录下 sql 内文件为原样交付副本，不修改 A/B/C/D 文件。终期验收以五人完整导入、独立 MySQL 复验记录及 A 终审为准。
'@
Write-Utf8 (Join-Path $dest '交付状态.md') ($deliveryStatus.Replace('__STATUS__',$status).Replace('__VERIFICATION_NOTE__',$verificationNote).Replace('__D_DOC__',$dDocStatus).Replace('__D_SQL__',$dSqlStatus).Replace('__D_REMARKS__',$dRemarks))
# Keep the integrated folder portable: preserve members' original test evidence and E's actual re-verification outputs.
# Do not rewrite or fabricate evidence. Matching names are allowed only when their contents are identical.
$resultTarget=Join-Path $dest 'results'
$resultHashes=@{}
foreach($letter in 'A','B','C','D','E'){
    if($null -eq $members[$letter]){continue}
    $resultSource=Join-Path $members[$letter].FullName 'results'
    if(!(Test-Path -LiteralPath $resultSource -PathType Container)){continue}
    New-Item -ItemType Directory -Force -Path $resultTarget | Out-Null
    foreach($file in (Get-ChildItem -LiteralPath $resultSource -File | Where-Object {$_.Extension -in '.tsv','.json','.txt'})){
        $hash=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        if($resultHashes.ContainsKey($file.Name) -and $resultHashes[$file.Name] -ne $hash){throw "Conflicting test evidence filename: $($file.Name)"}
        $resultHashes[$file.Name]=$hash
        $targetResult=Join-Path $resultTarget $file.Name
        Copy-Item -LiteralPath $file.FullName -Destination $targetResult -Force
        if((Get-FileHash -LiteralPath $targetResult -Algorithm SHA256).Hash -ne $hash){throw "Test evidence copy mismatch: $($file.Name)"}
    }
}
# Member A's aligned documents refer to high-resolution figures at figures/<filename>.
# Preserve original diagram assets so relative references remain usable in the integrated documents.
$figureTarget=Join-Path $dest 'figures'
$figureHashes=@{}
foreach($letter in 'A','B','C','D','E'){
    if($null -eq $members[$letter]){continue}
    $figureSource=Join-Path $members[$letter].FullName 'docs/figures'
    if(!(Test-Path -LiteralPath $figureSource -PathType Container)){continue}
    New-Item -ItemType Directory -Force -Path $figureTarget | Out-Null
    foreach($figure in (Get-ChildItem -LiteralPath $figureSource -File | Where-Object {$_.Extension -in '.png','.svg','.jpg','.jpeg','.pdf'})){
        $hash=(Get-FileHash -LiteralPath $figure.FullName -Algorithm SHA256).Hash
        if($figureHashes.ContainsKey($figure.Name) -and $figureHashes[$figure.Name] -ne $hash){throw "Conflicting figure filename: $($figure.Name)"}
        $figureHashes[$figure.Name]=$hash
        $targetFigure=Join-Path $figureTarget $figure.Name
        Copy-Item -LiteralPath $figure.FullName -Destination $targetFigure -Force
        if((Get-FileHash -LiteralPath $targetFigure -Algorithm SHA256).Hash -ne $hash){throw "Figure copy mismatch: $($figure.Name)"}
    }
}
Write-Host "Generated integration delivery: $dest"
Write-Host $status
