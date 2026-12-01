-- 从本 sql 目录启动 MySQL 8 客户端；仅用于新建课设测试库。
-- 当前 A/B/C/E 已汇总；D 的 05 SQL 与三阶段材料未齐，不能称为最终全组交付。
SOURCE 01_base_ddl.sql;
SOURCE 01_base_seed.sql;
SOURCE 02_course_ddl.sql;
SOURCE 02_course_seed.sql;
SOURCE 03_score_ddl.sql;
SOURCE 03_score_seed.sql;
SOURCE 04_exam_room_ddl.sql;
SOURCE 04_exam_room_seed.sql;
SOURCE 06_status_teacher_ddl.sql;
SOURCE 06_status_teacher_integration.sql;
SOURCE 06_status_teacher_seed.sql;
SOURCE 07_opt_rbac.sql;
