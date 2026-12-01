-- 一次性联调验收：需要 A/B/C/E DDL、seed 和 E integration，必须在独立验收库中执行。
-- 本脚本创建专用 ES_TEST* 数据以覆盖学分真正达标的正例，不修改 A/B/C 的任何代码。
SET NAMES utf8mb4;
USE edu_system;
DELIMITER $$
DROP PROCEDURE IF EXISTS sp_es_it_assert$$
CREATE PROCEDURE sp_es_it_assert(IN p_case VARCHAR(100),IN p_ok BOOLEAN)
BEGIN
  DECLARE v_message VARCHAR(128);
  IF p_ok IS NULL OR p_ok=0 THEN SET v_message=CONCAT('ES_TEST_FAIL: ',p_case); SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT=v_message; END IF;
  SELECT p_case AS test_case,'PASS' AS result;
END$$
DROP PROCEDURE IF EXISTS sp_es_it_error$$
CREATE PROCEDURE sp_es_it_error(IN p_case VARCHAR(100),IN p_sql TEXT,IN p_message VARCHAR(100))
BEGIN
  DECLARE v_error TEXT DEFAULT NULL;
  SET @es_test_sql=p_sql;
  PREPARE es_test_stmt FROM @es_test_sql;
  BEGIN
    DECLARE CONTINUE HANDLER FOR SQLSTATE '45000' GET DIAGNOSTICS CONDITION 1 v_error=MESSAGE_TEXT;
    EXECUTE es_test_stmt;
  END;
  DEALLOCATE PREPARE es_test_stmt;
  CALL sp_es_it_assert(p_case,v_error IS NOT NULL AND LOCATE(p_message,v_error)>0);
  SELECT p_case AS test_case,v_error AS actual_error;
END$$
DELIMITER ;

CALL sp_es_check_graduation('S001',@earned,@required,@eligible);
CALL sp_es_it_assert('ESI01 B学分接口真实种子数据',@earned=4.5 AND @required=12.0 AND @eligible=0);
CALL sp_es_it_assert('ESI02 毕业年级零学分学生仍有行',(SELECT COUNT(*)>0 FROM v_es_graduation_eligibility WHERE earned_elective_credits=0));
CALL sp_es_check_student_exam('S012',@deferrals);
CALL sp_es_it_assert('ESI03 C缓考待审可读取',@deferrals>0);
CALL sp_es_check_teacher_exam('T010',@exams);
CALL sp_es_it_assert('ESI04 C当前监考任务可读取',@exams>0);
CALL sp_es_apply_teacher('ESI_EXAM','T010','讲师','退休','T010','退休申请');
CALL sp_es_it_error('ESI05 监考未交接不可退休','CALL sp_es_review_teacher(''ESI_EXAM'',''已通过'',''ADMIN_E'',''通过'')','ES_EXAM');
CALL sp_es_review_teacher('ESI_EXAM','已驳回','ADMIN_E','尚有监考任务');
CALL sp_es_it_error('ESI06 C借用接口识别休学', 'CALL sp_er_apply_booking(''ESI_BADBOOK'',''S078'',NULL,''2026-1'',''R014'',18,18,''全'',6,5,6,40,1,''借用测试'')','ER_APPLICANT');
CALL sp_es_apply_teacher('ESI_RETIRE','T015','助教','退休','T015','已完成教学交接');
CALL sp_es_review_teacher('ESI_RETIRE','已通过','ADMIN_E','已核对课程及考试无未结任务');
CALL sp_es_it_assert('ESI07 无任务教师退休后退出在职名单',(SELECT status='退休' FROM teacher WHERE teacher_id='T015') AND NOT EXISTS(SELECT 1 FROM v_es_active_teacher WHERE teacher_id='T015'));
CALL sp_es_it_error('ESI08 退休师资资格拦截','CALL sp_es_require_teacher_active(''T015'')','ES_TEACHER');

-- 独立验收样本：历史学期的修读属于已结课数据，故直接按 A 的公开表写入种子记录；成绩严格走 B 的登记、提交、发布过程。
INSERT INTO student(student_id,student_name,gender,birth_date,grade,enrollment_status,is_graduating,admin_class_id,major_id,college_id)
VALUES('ES_TEST_GRAD','E验收学生','男','2005-01-01',2023,'在读',1,'CLS01','MAJ01','COL01');
UPDATE admin_class SET student_count=student_count+1 WHERE admin_class_id='CLS01';
INSERT INTO course(course_id,course_name,credit,hours,course_type,college_id) VALUES
 ('ES_TEST_C1','E验收专业选修一',6,96,'专业选修','COL01'),('ES_TEST_C2','E验收专业选修二',6,96,'专业选修','COL01'),
 ('ES_TEST_C3','E验收未发布课程',6,96,'专业选修','COL01');
INSERT INTO course_offering(offering_id,course_id,term_id,capacity,status) VALUES
 ('ES_TEST_O1','ES_TEST_C1','2025-1',10,'已结课'),('ES_TEST_O2','ES_TEST_C1','2025-2',10,'已结课'),
 ('ES_TEST_O3','ES_TEST_C2','2025-2',10,'已结课'),('ES_TEST_O4','ES_TEST_C3','2025-2',10,'已结课');
INSERT INTO offering_teacher(offering_id,teacher_id) VALUES ('ES_TEST_O1','T018'),('ES_TEST_O2','T018'),('ES_TEST_O3','T018'),('ES_TEST_O4','T018');
INSERT INTO enrollment(student_id,offering_id,status) VALUES
 ('ES_TEST_GRAD','ES_TEST_O1','已选'),('ES_TEST_GRAD','ES_TEST_O2','已选'),('ES_TEST_GRAD','ES_TEST_O3','已选'),('ES_TEST_GRAD','ES_TEST_O4','已选');
SET @e1=(SELECT enrollment_id FROM enrollment WHERE student_id='ES_TEST_GRAD' AND offering_id='ES_TEST_O1');
SET @e2=(SELECT enrollment_id FROM enrollment WHERE student_id='ES_TEST_GRAD' AND offering_id='ES_TEST_O2');
SET @e3=(SELECT enrollment_id FROM enrollment WHERE student_id='ES_TEST_GRAD' AND offering_id='ES_TEST_O3');
SET @e4=(SELECT enrollment_id FROM enrollment WHERE student_id='ES_TEST_GRAD' AND offering_id='ES_TEST_O4');
CALL sp_score_save(@e1,'T018',75,'正常');
CALL sp_score_save(@e2,'T018',80,'正常');
CALL sp_score_save(@e3,'T018',90,'正常');
CALL sp_score_save(@e4,'T018',95,'正常');
CALL sp_score_submit('ES_TEST_O1','T018');
CALL sp_score_publish('ES_TEST_O1','ADMIN_E','通过','验收已发布');
CALL sp_score_submit('ES_TEST_O2','T018');
CALL sp_score_publish('ES_TEST_O2','ADMIN_E','通过','验收已发布');
CALL sp_es_check_graduation('ES_TEST_GRAD',@earned,@required,@eligible);
CALL sp_es_it_assert('ESI09 重修去重且草稿不计学分',@earned=6 AND @required=12 AND @eligible=0);
CALL sp_score_submit('ES_TEST_O3','T018');
CALL sp_score_publish('ES_TEST_O3','ADMIN_E','通过','验收已发布');
CALL sp_es_check_graduation('ES_TEST_GRAD',@earned,@required,@eligible);
CALL sp_es_it_assert('ESI10 已发布及格学分达标',@earned=12 AND @eligible=1);
CALL sp_es_apply_status('ESI_GRAD','ES_TEST_GRAD','毕业',NULL,'ES_TEST_GRAD','毕业审核测试');
CALL sp_es_it_error('ESI11 未确认其他毕业条件拒绝','CALL sp_es_review_status(''ESI_GRAD'',''已通过'',''ADMIN_E'',''暂未核查毕设'',0)','ES_GRAD');
SET @es_count=(SELECT student_count FROM admin_class WHERE admin_class_id='CLS01');
CALL sp_es_review_status('ESI_GRAD','已通过','ADMIN_E','已确认培养方案、毕设及考试其他要求（验收模拟）',1);
CALL sp_es_it_assert('ESI12 毕业审批状态与快照正确',(SELECT enrollment_status='已毕业' FROM student WHERE student_id='ES_TEST_GRAD')
 AND (SELECT approval_status='已通过' AND earned_elective_credits=12 AND required_elective_credits=12 AND other_requirements_confirmed=1 FROM es_status_request WHERE request_id='ESI_GRAD'));
CALL sp_es_it_assert('ESI13 毕业扣减在籍人数并保留历史',(SELECT student_count=@es_count-1 FROM admin_class WHERE admin_class_id='CLS01')
 AND (SELECT COUNT(*)=4 FROM enrollment WHERE student_id='ES_TEST_GRAD') AND (SELECT COUNT(*)=0 FROM v_es_class_count_audit WHERE is_consistent=0));
CALL sp_es_it_assert('ESI14 服务不暴露家庭和联系方式',(SELECT COUNT(*)=0 FROM information_schema.columns WHERE table_schema='edu_system' AND table_name IN ('v_es_student_eligibility','v_es_graduation_candidates','v_es_active_teacher') AND column_name IN ('family_info','phone','email','birth_date')));

SELECT * FROM v_es_graduation_eligibility WHERE student_id IN ('S001','ES_TEST_GRAD') ORDER BY student_id;
SELECT * FROM v_es_earned_elective_by_course WHERE student_id='ES_TEST_GRAD' ORDER BY course_id;
SELECT * FROM v_es_teacher_exam_obligations WHERE teacher_id='T010';
SELECT * FROM v_es_student_pending_deferral WHERE student_id='S012';
DROP PROCEDURE sp_es_it_error;
DROP PROCEDURE sp_es_it_assert;
