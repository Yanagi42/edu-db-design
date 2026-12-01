# SQL 可复现脚本包

当前 A/B/C/E 已汇总；D 的 05 SQL 与三阶段材料未齐，不能称为最终全组交付。

打包时每个文件按 SHA-256 与成员原脚本逐字节核对，未修改他人代码。`SQL_manifest.csv` 的 `sha256_lf` 保存规范化 UTF-8（无 BOM、LF 换行）内容哈希，避免 Git 跨平台转换换行符导致误报；07 是组长的加分项（包含大样本造数及清理）。

在**本 sql 目录**启动 MySQL 客户端：

```powershell
mysql -u root -p --default-character-set=utf8mb4
```

进入后执行 `SOURCE 00_import_available.sql;`。需要含 07 时改用 `SOURCE 00_import_available_with_07.sql;`；D 文件齐备时可使用 `00_import_all.sql`。未齐则不能宣称全项目完整导入。

每个成员的测试应在独立基线执行：A 的 `02_course_test.sql` 从 A 的 01/02 基线开始；B/C 各自使用 A 与对应模块基线；E 可以在全可用模块基线上执行 `SOURCE 00_test_E.sql;`。不要将测试脚本当作常规生产初始化。A 的测试会改动选课与排课、B 测试会审批更正，E 测试会批准学籍和师资异动。D 的测试待其提交时按其说明运行。不要使用 `--force` 忽略错误。

Windows 用户亦可运行 E 的 `scripts/verify_local.ps1` 自动建立隔离的 MySQL 实例、执行验收与保存实际输出。