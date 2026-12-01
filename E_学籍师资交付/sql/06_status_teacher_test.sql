-- 一次性验收：仅在使用 A 种子数据的独立测试库中执行；会使用审批过程改变种子人员状态。
-- 可在没有 B/C/D 的底座上运行；联调测试另见 06_status_teacher_integration_test.sql。
SET NAMES utf8mb4;
USE edu_system;
DELIMITER $$
DROP PROCEDURE IF EXISTS sp_es_assert$$
CREATE PROCEDURE sp_es_assert(IN p_case VARCHAR(100),IN p_ok BOOLEAN)
BEGIN
  DECLARE v_message VARCHAR(128);
  IF p_ok IS NULL OR p_ok=0 THEN SET v_message=CONCAT('ES_TEST_FAIL: ',p_case); SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT=v_message; END IF;
  SELECT p_case AS test_case,'PASS' AS result;
END$$
DROP PROCEDURE IF EXISTS sp_es_expect_error$$
CREATE PROCEDURE sp_es_expect_error(IN p_case VARCHAR(100),IN p_sql TEXT,IN p_message VARCHAR(100))
BEGIN
  DECLARE v_error TEXT DEFAULT NULL;
  SET @es_test_sql=p_sql;
  PREPARE es_test_stmt FROM @es_test_sql;
  BEGIN
    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000' GET DIAGNOSTICS CONDITION 1 v_error=MESSAGE_TEXT;
    EXECUTE es_test_stmt;
  END;
  DEALLOCATE PREPARE es_test_stmt;
  CALL sp_es_assert(p_case,v_error IS NOT NULL AND LOCATE(p_message,v_error)>0);
  SELECT p_case AS test_case,v_error AS actual_error;
END$$
DELIMITER ;

CALL sp_es_assert('ES01 待审申请不改变学生状态', (SELECT enrollment_status='休学' FROM student WHERE student_id='S078'));
CALL sp_es_expect_error('ES02 同学生重复待审拒绝', 'CALL sp_es_apply_status(''EST_DUP'',''S078'',''复学'',NULL,''S078'',''重复申请'')','ES_PENDING');
CALL sp_es_expect_error('ES03 学籍资格校验拒绝休学', 'CALL sp_es_require_student_active(''S078'')','ES_STUDENT');
CALL sp_es_expect_error('ES04 A选课入口识别休学', 'CALL sp_enroll_student(''S078'',''O007'')','当前学籍状态不允许选课');
SET @es_class_count=(SELECT student_count FROM admin_class WHERE admin_class_id='CLS08');
CALL sp_es_review_status('ESS001','已通过','ADMIN_E','同意复学',NULL);
CALL sp_es_require_student_active('S078');
CALL sp_es_assert('ES05 复学通过且审批留痕', (SELECT s.enrollment_status='复学' AND r.result_status='复学' AND r.approval_status='已通过' AND r.reviewed_at IS NOT NULL
 FROM student s JOIN es_status_request r ON r.student_id=s.student_id WHERE r.request_id='ESS001'));
CALL sp_es_assert('ES06 休学复学不改变在籍人数',(SELECT student_count=@es_class_count FROM admin_class WHERE admin_class_id='CLS08'));
CALL sp_es_expect_error('ES07 禁止重复审批','CALL sp_es_review_status(''ESS001'',''已通过'',''ADMIN_E'',''重复审批'',NULL)','ES_REVIEWED');
CALL sp_es_apply_status('EST_SUSPEND','S078','休学',NULL,'S078','测试恢复原休学状态');
CALL sp_es_review_status('EST_SUSPEND','已通过','ADMIN_E','同意休学',NULL);
CALL sp_es_assert('ES08 休学审批同步资格',(SELECT can_participate=0 AND is_registered=1 FROM v_es_student_eligibility WHERE student_id='S078'));

CALL sp_es_expect_error('ES09 不合法转班拒绝','CALL sp_es_apply_status(''EST_BADCLASS'',''S031'',''转班'',''CLS06'',''S031'',''跨专业转班'')','ES_TARGET');
SET @es_c4=(SELECT student_count FROM admin_class WHERE admin_class_id='CLS04');
SET @es_c6=(SELECT student_count FROM admin_class WHERE admin_class_id='CLS06');
CALL sp_es_apply_status('EST_TRANSFER','S031','转专业','CLS06','S031','转入通信工程');
CALL sp_es_review_status('EST_TRANSFER','已通过','ADMIN_E','教务审核通过',NULL);
CALL sp_es_assert('ES10 转专业同步学院专业班级年级',(SELECT admin_class_id='CLS06' AND major_id='MAJ03' AND college_id='COL02' AND grade=2024 FROM student WHERE student_id='S031'));
CALL sp_es_assert('ES11 两班在籍计数原子维护', (SELECT student_count=@es_c4-1 FROM admin_class WHERE admin_class_id='CLS04') AND (SELECT student_count=@es_c6+1 FROM admin_class WHERE admin_class_id='CLS06'));
CALL sp_es_apply_status('EST_RESTORE','S031','转专业','CLS04','S031','测试恢复原专业');
CALL sp_es_review_status('EST_RESTORE','已通过','ADMIN_E','通过',NULL);
CALL sp_es_apply_status('EST_REPEAT','S002','留级','CLS02','S002','延后一个年级');
CALL sp_es_review_status('EST_REPEAT','已通过','ADMIN_E','通过',NULL);
CALL sp_es_assert('ES12 留级年级和毕业标志更新',(SELECT enrollment_status='留级' AND grade=2024 AND is_graduating=0 AND admin_class_id='CLS02' FROM student WHERE student_id='S002'));

CALL sp_es_apply_status('EST_REJECT','S080','退学',NULL,'S080','测试申请驳回');
CALL sp_es_review_status('EST_REJECT','已驳回','ADMIN_E','原因不充分',NULL);
CALL sp_es_assert('ES13 驳回不改变主数据',(SELECT enrollment_status='在读' FROM student WHERE student_id='S080') AND (SELECT approval_status='已驳回' AND result_status IS NULL FROM es_status_request WHERE request_id='EST_REJECT'));
CALL sp_es_apply_status('EST_WITHDRAW','S080','退学',NULL,'S080','个人原因');
CALL sp_es_review_status('EST_WITHDRAW','已通过','ADMIN_E','材料齐全',NULL);
CALL sp_es_assert('ES14 终止学籍减少在籍人数',(SELECT student_count=@es_class_count-1 FROM admin_class WHERE admin_class_id='CLS08') AND (SELECT is_registered=0 AND can_participate=0 FROM v_es_student_eligibility WHERE student_id='S080'));
CALL sp_es_expect_error('ES15 终止学籍不可直接复学','CALL sp_es_apply_status(''EST_BADRECALL'',''S080'',''复学'',NULL,''S080'',''复学'')','ES_TRANSITION');
CALL sp_es_assert('ES16 班级冗余计数一致',(SELECT COUNT(*)=0 FROM v_es_class_count_audit WHERE is_consistent=0));
CALL sp_es_assert('ES17 学生与家庭统计口径一致',(SELECT SUM(student_count) FROM v_es_student_stats)=(SELECT COUNT(*) FROM student) AND (SELECT SUM(student_count) FROM v_es_family_stats)=(SELECT COUNT(*) FROM v_es_student_eligibility WHERE is_registered=1));

CALL sp_es_expect_error('ES18 无效教师不可参与','CALL sp_es_require_teacher_active(''NO_TEACHER'')','ES_TEACHER');
CALL sp_es_review_teacher('EST001','已通过','ADMIN_E','符合职称评审条件');
CALL sp_es_assert('ES19 教师职称审批同步',(SELECT t.title='副教授' AND r.approval_status='已通过' FROM teacher t JOIN es_teacher_request r ON r.teacher_id=t.teacher_id WHERE r.request_id='EST001'));
CALL sp_es_expect_error('ES20 教师重复审批拒绝','CALL sp_es_review_teacher(''EST001'',''已通过'',''ADMIN_E'',''重复审批'')','ES_REVIEWED');
CALL sp_es_apply_teacher('EST_TEACHING','T001','教授','退休','T001','申请退休');
CALL sp_es_expect_error('ES21 授课未交接不得退休','CALL sp_es_review_teacher(''EST_TEACHING'',''已通过'',''ADMIN_E'',''通过'')','ES_TEACHING');
CALL sp_es_assert('ES22 教师审批失败回滚',(SELECT status='在职' FROM teacher WHERE teacher_id='T001') AND (SELECT approval_status='待审核' FROM es_teacher_request WHERE request_id='EST_TEACHING'));
CALL sp_es_review_teacher('EST_TEACHING','已驳回','ADMIN_E','先交接授课任务');
CALL sp_es_assert('ES23 在职师资按职称与年龄可核对',(SELECT SUM(teacher_count) FROM v_es_teacher_title_stats)=(SELECT COUNT(*) FROM v_es_active_teacher) AND (SELECT SUM(teacher_count) FROM v_es_teacher_age_stats)=(SELECT COUNT(*) FROM v_es_active_teacher));
CALL sp_es_expect_error('ES24 毕业学分不足或接口未接入','CALL sp_es_review_status(''ESS002'',''已通过'',''ADMIN_E'',''毕业审查'',1)','ES_GRAD');
CALL sp_es_assert('ES25 毕业拒绝未污染学籍',(SELECT enrollment_status='在读' FROM student WHERE student_id='S001') AND (SELECT approval_status='待审核' FROM es_status_request WHERE request_id='ESS002'));

-- 边界复验：在隔离测试库模拟其他有权管理员改过公共主数据，验证旧申请不会覆盖新状态。
CALL sp_es_apply_status('EST_STALE_S','S079','休学',NULL,'S079','旧状态快照校验');
UPDATE student SET enrollment_status='在读' WHERE student_id='S079';
CALL sp_es_expect_error('ES26 旧学籍申请不可覆盖新状态','CALL sp_es_review_status(''EST_STALE_S'',''已通过'',''ADMIN_E'',''通过'',NULL)','ES_STALE');
CALL sp_es_assert('ES27 旧学籍申请失败后保持待审',(SELECT enrollment_status='在读' FROM student WHERE student_id='S079') AND (SELECT approval_status='待审核' FROM es_status_request WHERE request_id='EST_STALE_S'));
CALL sp_es_review_status('EST_STALE_S','已驳回','ADMIN_E','原状态已变化，重新申请',NULL);
UPDATE student SET enrollment_status='留级' WHERE student_id='S079';
CALL sp_es_apply_teacher('EST_STALE_T','T018','教授','在职','T018','旧教师快照校验');
UPDATE teacher SET title='讲师' WHERE teacher_id='T018';
CALL sp_es_expect_error('ES28 旧教师申请不可覆盖新职称','CALL sp_es_review_teacher(''EST_STALE_T'',''已通过'',''ADMIN_E'',''通过'')','ES_STALE');
CALL sp_es_assert('ES29 旧教师申请失败后保持待审',(SELECT title='讲师' FROM teacher WHERE teacher_id='T018') AND (SELECT approval_status='待审核' FROM es_teacher_request WHERE request_id='EST_STALE_T'));
CALL sp_es_review_teacher('EST_STALE_T','已驳回','ADMIN_E','原信息已变化，重新申请');
UPDATE teacher SET title='副教授' WHERE teacher_id='T018';

SELECT * FROM v_es_class_count_audit ORDER BY admin_class_id;
SELECT * FROM v_es_teacher_title_stats ORDER BY college_id,title;
SELECT * FROM v_es_teacher_age_stats ORDER BY college_id,age_band;
SELECT request_id,student_id,change_type,approval_status,result_status,result_class_id FROM es_status_request ORDER BY request_id;
SELECT request_id,teacher_id,old_title,new_title,old_status,new_status,approval_status FROM es_teacher_request ORDER BY request_id;
DROP PROCEDURE sp_es_expect_error;
DROP PROCEDURE sp_es_assert;
