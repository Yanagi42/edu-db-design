# 成员 E：学籍管理、教师管理及全组集成

基于分工与交付清单及 A/B/C/D 当前接口，使用 MySQL 8.0.16+，只新增 E 所属对象与交付目录。A/B/C/D 的原始 SQL、文档与数据库结构均不改动。审批通过时按 A 的公共数据契约更新学生或教师的**业务数据**，不新建重复人员主表。

## 交付内容

| 位置 | 用途 |
|---|---|
| `docs/01_需求分析_E学籍师资.md` | 需求、用例、流程、概念 E-R |
| `docs/02_系统设计_E学籍师资.md` | 逻辑/物理设计、约束、接口、数据字典 |
| `docs/03_测试文档_E学籍师资.md` | 自动断言、正反例、实测记录、限制 |
| `sql/06_status_teacher_ddl.sql` | 两张审批表、九个视图、E 自有存储过程；仅依赖 A |
| `sql/06_status_teacher_integration.sql` | B 的成绩数据与 C 的考试视图适配（可选） |
| `sql/06_status_teacher_seed.sql` | 两条学籍申请、一条师资申请，复用 A 的种子人员 |
| `sql/06_status_teacher_test.sql` | 29 条学籍、师资、统计、审批、旧申请快照与异常断言 |
| `sql/06_status_teacher_integration_test.sql` | 14 条 B/C 联调及毕业正例断言 |
| `scripts/verify_local.ps1` | Windows MySQL 8 独立实例实测；不连接现有业务库 |
| `scripts/build_delivery.ps1` | 生成全组汇总文档、原样复制 SQL、校验清单和导入入口 |
| `results/` | 真实 MySQL 客户端的实测 TSV 与汇总记录 |
| `交付汇总/` | 五人三阶段合稿及 01–07 SQL 脚本包 |

## 导入与联调

在仓库根目录启动 `mysql -u root -p --default-character-set=utf8mb4`。已有 A 的 01/02 DDL 和 seed 时，只执行下列 E 文件；不要重复导入 A 课程造数。

```sql
SOURCE E_学籍师资交付/sql/06_status_teacher_ddl.sql;
-- B/C 均已安装时启用联调适配；否则暂跳过下一行，毕业、退休审批对未知接口拒绝放行。
SOURCE E_学籍师资交付/sql/06_status_teacher_integration.sql;
SOURCE E_学籍师资交付/sql/06_status_teacher_seed.sql;
```

需要全组 01–07 从空库完整导入时，从 `交付汇总/sql/` 目录启动 MySQL 客户端并执行 `SOURCE 00_import_all.sql;`。仅导入不含 07 优化的业务基线时使用 `00_import_available.sql`。`07_opt_rbac.sql` 含 A 的大样本压测和清理，必须只用于独立课设测试实例。

测试脚本会通过正规审批流程写入测试数据，**仅在独立测试库执行**，不要在已有业务数据上运行。A/B/C/D 测试也各自从独立基线验收，A 的课程测试会改变选课与排课，不能默认与其他测试混在同一批次。E 的基础与联调测试可连续执行一次。

## 给 A/B/C/D 的服务

| 消费方 | E 提供 | 使用方式 |
|---|---|---|
| A 课程 | `v_es_student_eligibility`、`sp_es_require_student_active`、`v_es_active_teacher`、`sp_es_require_teacher_active` | 学籍审批已直接同步 `student.enrollment_status`，A 原有选课过程自然读取新状态；新增流程可在写入前调用资格过程 |
| B 成绩 | `v_es_graduation_candidates`；`v_es_graduation_eligibility`（联调） | 以毕业年级学生为全集，包含无学分学生；B 保留历史成绩，不因异动删除记录 |
| C 考试与教室 | `v_es_student_eligibility`、`v_es_active_teacher` | 新申请/任课人员资格检查；C 原有借用过程能够读到更新后的学籍和在职状态，历史考试名册不强制改写 |
| D 毕设/评教 | `v_es_graduation_candidates`、`v_es_student_eligibility`、`v_es_active_teacher` | 毕设候选学生、导师及评教参与资格；合讲关系仍使用 A 的 `offering_teacher`，不重复建表 |

接口返回业务标识供授权调用方过滤，不宣称数据库登录个人行级隔离。需由组长的身份层核验教务员、教师、学生身份。历史成绩与考试、课题等活动不能因某人离校被自动删除。D 的毕设与评教逻辑以自身 05 脚本及文档为准；E 提供共享资格与人员视图，不替 D 维护其业务表。完整毕业条件仍需教务员按培养方案核验，不能将选修学分达标等同于全部毕业条件。

## 直接操作示例

```sql
-- A/C/D 可先校验资格（不合法 SIGNAL SQLSTATE 45000）
CALL sp_es_require_student_active('S011');
CALL sp_es_require_teacher_active('T001');
-- 查看毕业年级及选修学分（B 接入后）
SELECT * FROM v_es_graduation_eligibility WHERE student_id='S001';
-- 教务员审核种子申请（独立测试）
CALL sp_es_review_status('ESS001','已通过','ADM01','材料齐全，同意复学',NULL);
CALL sp_es_review_teacher('EST001','已通过','ADM01','通过职称评审');
SELECT * FROM v_es_class_count_audit;
SELECT * FROM v_es_teacher_title_stats;
SELECT * FROM v_es_teacher_age_stats;
```

## 当前验收和合稿状态

2026-12-01 使用真实 MySQL 8.0.43：E 最终复验独立 29/29、E 联调共 43/43 PASS；A 原始测试、B 原始测试均执行完毕，C 自动断言 90/90 PASS，D 自动断言 48/48 PASS。`00_import_all.sql` 的 01–07 汇总包实际从空库导入成功；压测清理后，公共基线与 E 种子记录、8 个班人数计数及 D 的十张表和关键种子数据均经包探针自动断言校验（2/2 PASS）。详见 `results/verification_summary.json` 及原始 TSV。A/B 的结果保留其原有手工判读口径，不额外声称全部为自动断言。

终期合稿须收齐五个成员的三阶段文档和 01–07 SQL，由以下命令严格验收：

```powershell
.\scripts\build_delivery.ps1 -RequireAll
.\scripts\verify_local.ps1 -RequireAll
.\scripts\build_delivery.ps1 -RequireAll
```

严格模式不允许静默跳过任一成员。完整导入入口为 `交付汇总/sql/00_import_all.sql`，实际验收范围和结果以 `results/verification_summary.json` 与 `交付汇总/交付状态.md` 为准。非严格模式可复现当前可用基线，但不能代替终期五人验收。
