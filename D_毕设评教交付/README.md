# 成员 D 交付：毕设管理、评教管理

本目录为成员 D 交付的 **毕设管理（4 项参考测）** 与 **评教管理（5 项参考测）** 全套三阶段文档、MySQL 8.0 SQL 脚本（前缀 `05_thesis_eval`）及真实 **MySQL Community Server 8.0.46** 从零库全量实测日志。基于组长 A 交付的公共底座 `01_base` 与课程模块 `02_course`（上游提交 `995b0d6`）单向扩展，**未修改其他任何成员的文件、表结构、触发器或存储过程**。

---

## 一、目录结构

```text
D_毕设评教交付/
├── README.md                                 # 本对接、导入与实测摘要说明
├── docs/
│   ├── 01_需求分析_D毕设评教.md               # 阶段 1：三角色用例图、16 项用例说明、4 张业务流程图、概念 E-R 子图
│   ├── 02_系统设计_D毕设评教.md               # 阶段 2：10 表逻辑/物理设计、生成列约束、反范式权衡、20 过程/12 触发器/10 视图说明
│   └── 03_测试文档_D毕设评教.md               # 阶段 3：MySQL 8.0.46 实测环境、种子基线、9 项必测 + 事务回滚 48/48 PASS 实录与答辩要点
├── sql/
│   ├── 05_thesis_eval_ddl.sql                # 10 张表、12 个触发器、20 个存储过程（15 公开写入口 + 5 内部辅助）、10 个视图
│   ├── 05_thesis_eval_seed.sql               # 14 课题（13 发布/1 驳回）、22 定题（8 未定题/5 优秀）、1 评教任务（71 份评教覆盖 12 教师）
│   └── 05_thesis_eval_test.sql               # 覆盖 9 项必测业务、多教师批量提交事务回滚与完整审批生命周期，共 48 条自动断言
└── results/
    └── 05_thesis_eval_mysql_docker.txt       # 真实 MySQL 8.0.46 容器从空库顺序导入 7 份脚本的完整实测输出（48/48 PASS）
```

---

## 二、数据库环境与导入顺序

- **版本要求**：**MySQL 8.0.16+**（已实测于 **MySQL 8.0.46**；依赖原生 `CHECK` 约束、存储生成列、`JSON_TABLE`、窗口函数及 `utf8mb4_0900_ai_ci` 排序规则；**请勿使用 MariaDB 替代**）。
- **库名与编码**：沿用公共库 `edu_system`，引擎与排序规则与 A 一致（`InnoDB / utf8mb4 / utf8mb4_0900_ai_ci`），脚本顶部不包含 `DROP DATABASE`。
- **从空库顺序导入命令**（在仓库根目录执行）：

```bash
# 1. 导入 A 公共底座与课程模块（空库基线）
mysql -u root -p --default-character-set=utf8mb4 < A_组长交付/sql/01_base_ddl.sql
mysql -u root -p --default-character-set=utf8mb4 < A_组长交付/sql/01_base_seed.sql
mysql -u root -p --default-character-set=utf8mb4 < A_组长交付/sql/02_course_ddl.sql
mysql -u root -p --default-character-set=utf8mb4 < A_组长交付/sql/02_course_seed.sql

# 2. 导入 D 毕设与评教模块（DDL -> 造数 -> 自动测试）
mysql -u root -p --default-character-set=utf8mb4 < D_毕设评教交付/sql/05_thesis_eval_ddl.sql
mysql -u root -p --default-character-set=utf8mb4 < D_毕设评教交付/sql/05_thesis_eval_seed.sql
mysql -u root -p --default-character-set=utf8mb4 < D_毕设评教交付/sql/05_thesis_eval_test.sql
```

> **执行说明**：
> 1. `05_thesis_eval_ddl.sql` 与 `05_thesis_eval_seed.sql` 面向空库一次性执行（不含 `DROP TABLE`），如需复测请先重建测试库。
> 2. `05_thesis_eval_test.sql` 第 6 项超时拦截会通过 `DO SLEEP(...)` 实等约 5 秒越过截止时刻，整份测试脚本总耗时约 6 秒，属正常现象。
> 3. 批量执行请勿加 `--force`；任一断言失败均会 `SIGNAL SQLSTATE '45000'` 立即中止。

---

## 三、核心对象总览（与全组零命名冲突）

| 对象类别 | 数量 | 命名规范 | 核心覆盖范围 |
| :--- | :---: | :--- | :--- |
| 数据表 | **10** | `thesis_*`（6 表）、`eval_*`（4 表） | 课题、限选专业、选题指导关系、过程材料、题目/导师变更；评教任务、指标、提交主表、逐项得分明细 |
| 触发器 | **12** | `trg_te_*` | 成绩录入前置门控、评教任务草稿/发布校验、指标锁定、提交资格/时段/不可变约束、分值区间校验 |
| 存储过程 | **20** | `sp_te_*` | 15 个公开事务写入口（毕设 11 + 评教 4）+ 5 个内部锁与资格校验辅助过程 |
| 视图 | **10** | `v_te_*` | 未选题毕业名单、90 分以上优秀名单、实时任务状态、有效评教、匿名建议、分项/课程/教师排名与后 10% 名单 |

---

## 四、已有实测验证结果

2026-12-01 已在临时隔离的 **Docker MySQL Community Server 8.0.46（Linux aarch64，严格 `sql_mode`、`+08:00`）** 环境中，从空库（`edu_system_before_import = 0`）依次导入上游提交 `995b0d6` 的 A 底座 4 份脚本与 D 的 3 份脚本（全部 7 份脚本 SHA-256 已留档）：

- 7 份脚本全部 **`exit 0`** 无报错执行完毕；
- 自动化测试结果：**`PASS: 48 | FAIL: 0`**（19 条正向断言 + 29 条负向错误码/消息拦截断言，含多教师合讲批量提交中途超分整笔回滚验证）；
- 完整原始日志见 [results/05_thesis_eval_mysql_docker.txt](results/05_thesis_eval_mysql_docker.txt)，详细逐项实测表与验收说明见 [docs/03_测试文档_D毕设评教.md](docs/03_测试文档_D毕设评教.md)。

---

## 五、给成员 E 的合稿说明

1. **三阶段文档直接合入**：`docs/01_需求分析_D毕设评教.md`、`docs/02_系统设计_D毕设评教.md`、`docs/03_测试文档_D毕设评教.md` 已按全组统一公共实体名称撰写，Mermaid 图可直接渲染或导出图片。
2. **全组 SQL 汇总顺序**：`01_base` → `02_course` → `03_score`（B） / `04_exam_room`（C） / `05_thesis_eval`（D） / `06_status_teacher`（E） → `07_opt_rbac`（A）。D 模块与 B、C、E 零依赖且无任何对象重名。
3. **身份边界**：与 B、C 一致，D 模块在表内以 `reviewer_ref` / `office_reviewer_ref` / `publisher_ref` 留存教务员审计标识，不强依赖可选脚本 `07_opt_rbac.sql`；正式账号映射与视图行级授权在集成层由 A 统一配置。
