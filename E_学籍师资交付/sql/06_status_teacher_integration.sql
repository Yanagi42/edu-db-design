-- E 的可选联调适配层：在 A、B、C、E DDL 都已导入后安装。
-- 只读 B 的公开成绩/修读接口、C 的公开考试视图；只替换 E 自己的占位过程。
SET NAMES utf8mb4;
USE edu_system;

-- 与 B 的 BR-CJ-10、03_score_test.sql 第 8 项完全一致：有效修读、已发布正常成绩、>=60、专业选修、课程去重。
CREATE OR REPLACE VIEW v_es_earned_elective_by_course AS
SELECT e.student_id,co.course_id,MAX(c.credit) AS credit
FROM enrollment e JOIN score s ON s.enrollment_id=e.enrollment_id
JOIN course_offering co ON co.offering_id=e.offering_id JOIN course c ON c.course_id=co.course_id
WHERE e.status='已选' AND s.score_status='已发布' AND s.exam_status='正常'
  AND s.score_value>=60 AND c.course_type='专业选修'
GROUP BY e.student_id,co.course_id;

CREATE OR REPLACE VIEW v_es_graduation_eligibility AS
SELECT g.student_id,g.student_name,g.admin_class_id,g.major_id,g.college_id,g.grade,g.enrollment_status,
  g.status_eligible,g.required_elective_credits,COALESCE(SUM(e.credit),0) AS earned_elective_credits,
  GREATEST(g.required_elective_credits-COALESCE(SUM(e.credit),0),0) AS missing_elective_credits,
  (g.status_eligible=1 AND COALESCE(SUM(e.credit),0)>=g.required_elective_credits) AS elective_eligible
FROM v_es_graduation_candidates g LEFT JOIN v_es_earned_elective_by_course e ON e.student_id=g.student_id
GROUP BY g.student_id,g.student_name,g.admin_class_id,g.major_id,g.college_id,g.grade,g.enrollment_status,g.status_eligible,g.required_elective_credits;

-- C 已有教师考试视图包含合讲教师和监考教师，保留两类职责；保守地以学期未结束视为有待交接任务。
CREATE OR REPLACE VIEW v_es_teacher_exam_obligations AS
SELECT x.teacher_id,x.exam_id,x.term_id,x.offering_id,x.is_invigilator,x.is_instructor
FROM v_er_teacher_exam x JOIN term t ON t.term_id=x.term_id WHERE t.status<>'已结束';

-- C 的待审核缓考阻止自动毕业终审；已通过缓考是否已补考还需要 B/教务员确认。
CREATE OR REPLACE VIEW v_es_student_pending_deferral AS
SELECT student_id,exam_id,term_id,offering_id
FROM v_er_student_exam WHERE deferral_status='待审核';

DELIMITER $$
DROP PROCEDURE IF EXISTS sp_es_check_graduation$$
CREATE PROCEDURE sp_es_check_graduation(IN p_student VARCHAR(16),OUT p_earned DECIMAL(10,1),
  OUT p_required DECIMAL(5,1),OUT p_eligible TINYINT)
BEGIN
  SET p_earned=NULL,p_required=NULL,p_eligible=0;
  SELECT earned_elective_credits,required_elective_credits,elective_eligible
  INTO p_earned,p_required,p_eligible FROM v_es_graduation_eligibility WHERE student_id=p_student;
END$$

DROP PROCEDURE IF EXISTS sp_es_check_teacher_exam$$
CREATE PROCEDURE sp_es_check_teacher_exam(IN p_teacher VARCHAR(16),OUT p_open_exams INT)
BEGIN
  SELECT COUNT(*) INTO p_open_exams FROM v_es_teacher_exam_obligations WHERE teacher_id=p_teacher;
END$$

DROP PROCEDURE IF EXISTS sp_es_check_student_exam$$
CREATE PROCEDURE sp_es_check_student_exam(IN p_student VARCHAR(16),OUT p_pending_deferrals INT)
BEGIN
  SELECT COUNT(*) INTO p_pending_deferrals FROM v_es_student_pending_deferral WHERE student_id=p_student;
END$$
DELIMITER ;
