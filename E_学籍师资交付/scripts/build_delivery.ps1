# Generate an integrated delivery from the current repository. Only writes below E.
[CmdletBinding()]
param()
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
$status = if ($dReady) { 'A/B/C/D/E 文件已收齐；仍须以实际复验结果为准。' } else { '当前 A/B/C/E 已汇总；D 的 05 SQL 与三阶段材料未齐，不能称为最终全组交付。' }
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
$manifest | Export-Csv -LiteralPath (Join-Path $dest 'SQL_manifest.csv') -NoTypeInformation -Encoding UTF8

$entry = "-- 从本 sql 目录启动 MySQL 8 客户端；仅用于新建课设测试库。`n-- $status`n" + (($baseline | ForEach-Object {"SOURCE $_;"}) -join "`n") + "`n"
Write-Utf8 (Join-Path $sqlDir '00_import_available.sql') $entry
Write-Utf8 (Join-Path $sqlDir '00_import_available_with_07.sql') ($entry+"SOURCE 07_opt_rbac.sql;`n")
if ($dReady) { Write-Utf8 (Join-Path $sqlDir '00_import_all.sql') ($entry+"SOURCE 07_opt_rbac.sql;`n") }
elseif (Test-Path -LiteralPath (Join-Path $sqlDir '00_import_all.sql')) {
    # Avoid a stale all-module entry misleading users; overwrite with explicit failure rather than deleting files.
    Write-Utf8 (Join-Path $sqlDir '00_import_all.sql') "-- D 未齐，完整导入入口不可用。请使用 00_import_available.sql。`nSIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='D module missing';`n"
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

进入后执行 `SOURCE 00_import_available.sql;`。需要含 07 时改用 `SOURCE 00_import_available_with_07.sql;`；D 文件齐备时可使用 `00_import_all.sql`。未齐则不能宣称全项目完整导入。

每个成员的测试应在独立基线执行：A 的 `02_course_test.sql` 从 A 的 01/02 基线开始；B/C 各自使用 A 与对应模块基线；E 可以在全可用模块基线上执行 `SOURCE 00_test_E.sql;`。不要将测试脚本当作常规生产初始化。A 的测试会改动选课与排课、B 测试会审批更正，E 测试会批准学籍和师资异动。D 的测试待其提交时按其说明运行。不要使用 `--force` 忽略错误。

Windows 用户亦可运行 E 的 `scripts/verify_local.ps1` 自动建立隔离的 MySQL 实例、执行验收与保存实际输出。
'@
Write-Utf8 (Join-Path $sqlDir 'README.md') ($sqlReadme.Replace('__STATUS__',$status))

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
  学生 ||--o{ 修读记录 : 选退课
  教学班 ||--o{ 修读记录 : 包含
  学生 ||--o{ 免修免听申请 : 提交
  教学班 ||--o{ 免修免听申请 : 对应
  修读记录 ||--o| 课程成绩 : 对应
  课程成绩 ||--o{ 成绩修改申请 : 更正
  课程成绩 ||--o{ 查卷复核申请 : 复核
  教学班 ||--o| 考试 : 正考
  教师 ||--o{ 考试 : 监考
  教室 ||--o{ 考试 : 举行
  修读记录 ||--o{ 缓考申请 : 申请
  考试 ||--o{ 缓考申请 : 对应
  教室 ||--o{ 教室借用申请 : 使用
  学生 o|--o{ 教室借用申请 : 提交
  教师 o|--o{ 教室借用申请 : 提交
  学生 ||--o{ 学籍异动申请 : 申请
  行政班级 o|--o{ 学籍异动申请 : 目标班
  教师 ||--o{ 教师变更申请 : 申请
```

教室借用的学生/教师申请人二选一。学籍毕业资格、排课与占用、学分统计属于派生业务结果而非重复主表。D 的毕设课题、选题、过程/变更审批与评教发布、教师评分、统计需接入公共学生、教师、教学班、合讲关系；具体实体及基数以 D 的独立稿为准，当前不编造其实现。
'@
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
    if ($stage -eq '02') {[void]$sb.AppendLine("`n## 物理接口统一`n关系模式与数据字典按后续各组章节查阅。A 提供 01/02 及 07，B 提供 03，C 提供 04，D 提供 05（待齐），E 提供 06 及 B/C 只读适配。完整文件名和原样复制哈希见 SQL_manifest.csv。")}
    if ($stage -eq '03') {[void]$sb.AppendLine("`n## 实测来源说明`nA/B/C 模块原报告中的实测属于原成员；E 同机复验记录位于 E/results。D 待交付，因此不统计为已验证。测试与初始化区别说明见 sql/README.md。")}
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

| 成员 | 需求/设计/测试 | SQL | 备注 |
|---|---|---|---|
| A | 已收齐 | 01、02、07 | 保留原文件；07 独立大样本测试 |
| B | 已收齐 | 03 | 保留原文件及接口审查 |
| C | 已收齐 | 04 | 保留原文件与实测 |
| D | __D_DOC__ | __D_SQL__ | 未齐时不声明完整验收 |
| E | 已完成 | 06 | 独立模块与 B/C 适配、真实自动断言 |

三阶段合稿随成员文件重建。`SQL_manifest.csv` 逐份保存原始脚本规范化 UTF-8 LF SHA-256；生成时另做逐字节复制校验。本目录下 sql 内文件为原样交付副本，不修改 A/B/C/D 文件。D 到齐后重跑构建脚本及独立 MySQL 复验，由 A 终审确认。
'@
Write-Utf8 (Join-Path $dest '交付状态.md') ($deliveryStatus.Replace('__STATUS__',$status).Replace('__D_DOC__',$(if($dReady){'已收齐'}else{'待齐'})).Replace('__D_SQL__',$(if($dReady){'05'}else{'05 待齐'})))
# Keep the integrated folder portable: include only actual E verifier outputs (no fabricated screenshots).
$resultSource=Join-Path $e 'results'
$resultTarget=Join-Path $dest 'results'
if(Test-Path -LiteralPath $resultSource){
    New-Item -ItemType Directory -Force -Path $resultTarget | Out-Null
    Get-ChildItem -LiteralPath $resultSource -File | Where-Object { $_.Extension -in '.tsv','.json','.txt' } | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $resultTarget $_.Name) -Force }
}
Write-Host "Generated integration delivery: $dest"
Write-Host $status
