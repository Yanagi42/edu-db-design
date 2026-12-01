-- 从本 sql 目录启动 MySQL 8 客户端；仅用于新建课设测试库。
-- A/B/C/D/E 五人材料齐备，01–07 完整导入与五人独立复验均已通过。
SOURCE 01_base_ddl.sql;
SOURCE 01_base_seed.sql;
SOURCE 02_course_ddl.sql;
SOURCE 02_course_seed.sql;
SOURCE 03_score_ddl.sql;
SOURCE 03_score_seed.sql;
SOURCE 04_exam_room_ddl.sql;
SOURCE 04_exam_room_seed.sql;
SOURCE 05_thesis_eval_ddl.sql;
SOURCE 05_thesis_eval_seed.sql;
SOURCE 06_status_teacher_ddl.sql;
SOURCE 06_status_teacher_integration.sql;
SOURCE 06_status_teacher_seed.sql;
SOURCE 07_opt_rbac.sql;
