-- E 学籍/教师管理。MySQL 8.0.16+；仅依赖 A 的 01/02。
-- 不修改其他模块的表结构、触发器、过程或代码。业务审批通过后更新公共主数据。
SET NAMES utf8mb4;
USE edu_system;

CREATE TABLE IF NOT EXISTS es_status_request (
  request_id VARCHAR(16) NOT NULL,
  student_id VARCHAR(16) NOT NULL,
  change_type ENUM('休学','复学','留级','转班','转专业','退学','肄业','毕业') NOT NULL,
  old_status ENUM('在读','休学','复学','留级','退学','肄业','已毕业') NOT NULL,
  old_class_id VARCHAR(16) NOT NULL,
  old_grade SMALLINT UNSIGNED NOT NULL,
  old_major_id VARCHAR(16) NOT NULL,
  old_college_id VARCHAR(16) NOT NULL,
  new_class_id VARCHAR(16) NULL,
  reason VARCHAR(255) NOT NULL,
  applicant VARCHAR(32) NOT NULL COMMENT '已授权的申请人业务标识',
  approval_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
  pending_student_id VARCHAR(16) GENERATED ALWAYS AS (IF(approval_status='待审核',student_id,NULL)) STORED,
  applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  reviewer VARCHAR(32) NULL,
  reviewed_at DATETIME NULL,
  review_comment VARCHAR(255) NULL,
  result_status ENUM('在读','休学','复学','留级','退学','肄业','已毕业') NULL,
  result_class_id VARCHAR(16) NULL,
  earned_elective_credits DECIMAL(10,1) NULL COMMENT '毕业审批时的已获学分快照',
  required_elective_credits DECIMAL(5,1) NULL,
  other_requirements_confirmed TINYINT NULL COMMENT '教务员确认培养方案及毕设等其他条件',
  PRIMARY KEY(request_id),
  UNIQUE KEY uk_es_status_pending(pending_student_id),
  KEY idx_es_status_student(student_id,applied_at),
  KEY idx_es_status_approval(approval_status,applied_at),
  CONSTRAINT fk_es_sr_student FOREIGN KEY(student_id) REFERENCES student(student_id),
  CONSTRAINT fk_es_sr_old_class FOREIGN KEY(old_class_id) REFERENCES admin_class(admin_class_id),
  CONSTRAINT fk_es_sr_old_major FOREIGN KEY(old_major_id) REFERENCES major(major_id),
  CONSTRAINT fk_es_sr_old_college FOREIGN KEY(old_college_id) REFERENCES college(college_id),
  CONSTRAINT fk_es_sr_new_class FOREIGN KEY(new_class_id) REFERENCES admin_class(admin_class_id),
  CONSTRAINT fk_es_sr_result_class FOREIGN KEY(result_class_id) REFERENCES admin_class(admin_class_id),
  CONSTRAINT ck_es_sr_reason CHECK(CHAR_LENGTH(TRIM(reason))>0 AND CHAR_LENGTH(TRIM(applicant))>0),
  CONSTRAINT ck_es_sr_target CHECK((change_type IN ('留级','转班','转专业') AND new_class_id IS NOT NULL) OR
    (change_type NOT IN ('留级','转班','转专业') AND new_class_id IS NULL)),
  CONSTRAINT ck_es_sr_review CHECK((approval_status='待审核' AND reviewer IS NULL AND reviewed_at IS NULL AND review_comment IS NULL) OR
    (approval_status<>'待审核' AND reviewer IS NOT NULL AND CHAR_LENGTH(TRIM(reviewer))>0 AND reviewed_at IS NOT NULL AND review_comment IS NOT NULL AND CHAR_LENGTH(TRIM(review_comment))>0)),
  CONSTRAINT ck_es_sr_result CHECK((approval_status='已通过' AND result_status IS NOT NULL AND result_class_id IS NOT NULL) OR
    (approval_status<>'已通过' AND result_status IS NULL AND result_class_id IS NULL)),
  CONSTRAINT ck_es_sr_graduation CHECK((approval_status='已通过' AND change_type='毕业' AND
    earned_elective_credits IS NOT NULL AND required_elective_credits IS NOT NULL AND earned_elective_credits>=required_elective_credits AND other_requirements_confirmed=1 AND other_requirements_confirmed IS NOT NULL) OR
    ((approval_status<>'已通过' OR change_type<>'毕业') AND earned_elective_credits IS NULL AND required_elective_credits IS NULL AND other_requirements_confirmed IS NULL))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='学籍异动申请、审批与状态快照';

CREATE TABLE IF NOT EXISTS es_teacher_request (
  request_id VARCHAR(16) NOT NULL,
  teacher_id VARCHAR(16) NOT NULL,
  old_title ENUM('教授','副教授','讲师','助教') NOT NULL,
  old_status ENUM('在职','离职','退休') NOT NULL,
  new_title ENUM('教授','副教授','讲师','助教') NOT NULL,
  new_status ENUM('在职','离职','退休') NOT NULL,
  reason VARCHAR(255) NOT NULL,
  applicant VARCHAR(32) NOT NULL,
  approval_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
  pending_teacher_id VARCHAR(16) GENERATED ALWAYS AS (IF(approval_status='待审核',teacher_id,NULL)) STORED,
  applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  reviewer VARCHAR(32) NULL,
  reviewed_at DATETIME NULL,
  review_comment VARCHAR(255) NULL,
  PRIMARY KEY(request_id),
  UNIQUE KEY uk_es_teacher_pending(pending_teacher_id),
  KEY idx_es_tr_teacher(teacher_id,applied_at),
  KEY idx_es_tr_status(approval_status,applied_at),
  CONSTRAINT fk_es_tr_teacher FOREIGN KEY(teacher_id) REFERENCES teacher(teacher_id),
  CONSTRAINT ck_es_tr_changed CHECK(old_title<>new_title OR old_status<>new_status),
  CONSTRAINT ck_es_tr_reason CHECK(CHAR_LENGTH(TRIM(reason))>0 AND CHAR_LENGTH(TRIM(applicant))>0),
  CONSTRAINT ck_es_tr_review CHECK((approval_status='待审核' AND reviewer IS NULL AND reviewed_at IS NULL AND review_comment IS NULL) OR
   (approval_status<>'待审核' AND reviewer IS NOT NULL AND CHAR_LENGTH(TRIM(reviewer))>0 AND reviewed_at IS NOT NULL AND review_comment IS NOT NULL AND CHAR_LENGTH(TRIM(review_comment))>0))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='教师职称及在职状态变更审批';

-- 给 A/B/C/D 调用的只读接口，不暴露家庭信息、出生日期、联系方式。
CREATE OR REPLACE VIEW v_es_student_eligibility AS
SELECT student_id,student_name,admin_class_id,major_id,college_id,grade,enrollment_status,is_graduating,
  (enrollment_status IN ('在读','复学','留级')) AS can_participate,
  (enrollment_status IN ('在读','复学','留级','休学')) AS is_registered
FROM student;

CREATE OR REPLACE VIEW v_es_graduation_candidates AS
SELECT s.student_id,s.student_name,s.admin_class_id,s.major_id,s.college_id,s.grade,s.enrollment_status,
  m.required_elective_credits,(s.enrollment_status IN ('在读','复学','留级')) AS status_eligible
FROM student s JOIN major m ON m.major_id=s.major_id WHERE s.is_graduating=1;

CREATE OR REPLACE VIEW v_es_active_teacher AS
SELECT teacher_id,teacher_name,college_id,title FROM teacher WHERE status='在职';

CREATE OR REPLACE VIEW v_es_student_stats AS
SELECT college_id,major_id,grade,enrollment_status,COUNT(*) AS student_count
FROM student GROUP BY college_id,major_id,grade,enrollment_status;

-- 家庭情况统计仅供授权教务员，不用于其他模块或公开查询。
CREATE OR REPLACE VIEW v_es_family_stats AS
SELECT college_id,COALESCE(NULLIF(TRIM(family_info),''),'未填写') AS family_category,COUNT(*) AS student_count
FROM student WHERE enrollment_status IN ('在读','复学','留级','休学')
GROUP BY college_id,COALESCE(NULLIF(TRIM(family_info),''),'未填写');

CREATE OR REPLACE VIEW v_es_teacher_title_stats AS
SELECT college_id,title,COUNT(*) AS teacher_count FROM teacher WHERE status='在职' GROUP BY college_id,title;

CREATE OR REPLACE VIEW v_es_teacher_age_stats AS
SELECT college_id,CASE WHEN age<30 THEN '30岁以下' WHEN age<40 THEN '30-39岁'
  WHEN age<50 THEN '40-49岁' WHEN age<60 THEN '50-59岁' ELSE '60岁及以上' END AS age_band,
  COUNT(*) AS teacher_count
FROM teacher WHERE status='在职' GROUP BY college_id,age_band;

CREATE OR REPLACE VIEW v_es_class_count_audit AS
SELECT ac.admin_class_id,ac.student_count AS stored_count,
  COUNT(s.student_id) AS actual_count,ac.student_count=COUNT(s.student_id) AS is_consistent
FROM admin_class ac LEFT JOIN student s ON s.admin_class_id=ac.admin_class_id
  AND s.enrollment_status IN ('在读','复学','留级','休学')
GROUP BY ac.admin_class_id,ac.student_count;

CREATE OR REPLACE VIEW v_es_teacher_age_audit AS
SELECT teacher_id,age AS stored_age,TIMESTAMPDIFF(YEAR,birth_date,CURRENT_DATE) AS actual_age,
  age=TIMESTAMPDIFF(YEAR,birth_date,CURRENT_DATE) AS is_consistent FROM teacher;

DELIMITER $$
-- 适配接口：独立开发时不依赖 B/C；B/C 到齐后再安装 06_status_teacher_integration.sql。
DROP PROCEDURE IF EXISTS sp_es_check_graduation$$
CREATE PROCEDURE sp_es_check_graduation(IN p_student VARCHAR(16),OUT p_earned DECIMAL(10,1),
  OUT p_required DECIMAL(5,1),OUT p_eligible TINYINT)
BEGIN
  SET p_earned=NULL,p_required=NULL,p_eligible=0;
  SELECT required_elective_credits INTO p_required FROM v_es_graduation_candidates WHERE student_id=p_student;
  -- 成绩接口未连接，不能默认为零或判定通过。
END$$

DROP PROCEDURE IF EXISTS sp_es_check_teacher_exam$$
CREATE PROCEDURE sp_es_check_teacher_exam(IN p_teacher VARCHAR(16),OUT p_open_exams INT)
BEGIN
  SET p_open_exams=NULL; -- C 未接入：未知，集成后使用 v_er_teacher_exam。
END$$

DROP PROCEDURE IF EXISTS sp_es_check_student_exam$$
CREATE PROCEDURE sp_es_check_student_exam(IN p_student VARCHAR(16),OUT p_pending_deferrals INT)
BEGIN
  SET p_pending_deferrals=NULL; -- C 未接入。
END$$

DROP PROCEDURE IF EXISTS sp_es_require_student_active$$
CREATE PROCEDURE sp_es_require_student_active(IN p_student VARCHAR(16))
BEGIN
  IF NOT EXISTS(SELECT 1 FROM v_es_student_eligibility WHERE student_id=p_student AND can_participate=1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_STUDENT: 学生不存在或学籍状态不可参加';
  END IF;
END$$

DROP PROCEDURE IF EXISTS sp_es_require_teacher_active$$
CREATE PROCEDURE sp_es_require_teacher_active(IN p_teacher VARCHAR(16))
BEGIN
  IF NOT EXISTS(SELECT 1 FROM v_es_active_teacher WHERE teacher_id=p_teacher) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TEACHER: 教师不存在或非在职';
  END IF;
END$$

-- 仅内部调用；调用方先对学生行加锁。目标班组织属性以 A 主表为准。
DROP PROCEDURE IF EXISTS sp_es_resolve_status$$
CREATE PROCEDURE sp_es_resolve_status(IN p_student VARCHAR(16),IN p_type VARCHAR(8),IN p_target VARCHAR(16),
  OUT p_status VARCHAR(8),OUT p_class VARCHAR(16),OUT p_major VARCHAR(16),OUT p_college VARCHAR(16),
  OUT p_grade INT,OUT p_grad TINYINT)
BEGIN
  DECLARE v_status VARCHAR(8); DECLARE v_class VARCHAR(16); DECLARE v_major VARCHAR(16);
  DECLARE v_college VARCHAR(16); DECLARE v_grade INT; DECLARE v_grad TINYINT;
  DECLARE v_duration INT; DECLARE v_year INT; DECLARE v_current_count INT;
  SELECT enrollment_status,admin_class_id,major_id,college_id,grade,is_graduating
  INTO v_status,v_class,v_major,v_college,v_grade,v_grad FROM student WHERE student_id=p_student FOR UPDATE;
  IF v_status IS NULL OR v_status IN ('退学','肄业','已毕业') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TRANSITION: 学生不存在或已终止学籍';
  END IF;
  IF p_type IS NULL OR p_type NOT IN ('休学','复学','留级','转班','转专业','退学','肄业','毕业') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TRANSITION: 异动类型无效';
  END IF;
  SET p_status=v_status,p_class=v_class,p_major=v_major,p_college=v_college,p_grade=v_grade,p_grad=v_grad;
  IF p_type IN ('留级','转班','转专业') THEN
    IF v_status NOT IN ('在读','复学','留级') OR p_target IS NULL OR p_target=v_class THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TARGET: 须选择不同的合法目标班';
    END IF;
    SET p_class=NULL;
    SELECT ac.admin_class_id,ac.major_id,ac.college_id,ac.grade,m.duration_years
      INTO p_class,p_major,p_college,p_grade,v_duration
    FROM admin_class ac JOIN major m ON m.major_id=ac.major_id AND m.college_id=ac.college_id
    WHERE ac.admin_class_id=p_target;
    IF p_class IS NULL OR (p_type='留级' AND (p_major<>v_major OR p_grade<=v_grade))
      OR (p_type='转班' AND (p_major<>v_major OR p_grade<>v_grade))
      OR (p_type='转专业' AND (p_major=v_major OR p_grade<>v_grade)) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TARGET: 目标班专业或年级不符合异动类型';
    END IF;
    SELECT COUNT(*),MAX(YEAR(start_date)) INTO v_current_count,v_year FROM term WHERE is_current=1;
    IF v_current_count<>1 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TERM: 当前学期不唯一'; END IF;
    -- 春季沿用该学年第一年的口径；academic_year 由 A 定义为 YYYY-YYYY。
    SELECT CAST(LEFT(academic_year,4) AS UNSIGNED) INTO v_year FROM term WHERE is_current=1;
    SET p_grad=(v_year-p_grade>=v_duration-1);
    IF p_type='留级' THEN SET p_status='留级'; END IF;
  ELSE
    IF p_target IS NOT NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TARGET: 此异动不能指定目标班'; END IF;
    IF p_type='休学' AND v_status IN ('在读','复学','留级') THEN SET p_status='休学';
    ELSEIF p_type='复学' AND v_status='休学' THEN SET p_status='复学';
    ELSEIF p_type IN ('退学','肄业') THEN SET p_status=p_type;
    ELSEIF p_type='毕业' AND v_status IN ('在读','复学','留级') AND v_grad=1 THEN SET p_status='已毕业';
    ELSE SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TRANSITION: 当前状态不允许此异动'; END IF;
  END IF;
END$$

DROP PROCEDURE IF EXISTS sp_es_apply_status$$
CREATE PROCEDURE sp_es_apply_status(IN p_id VARCHAR(16),IN p_student VARCHAR(16),IN p_type VARCHAR(8),
  IN p_target VARCHAR(16),IN p_applicant VARCHAR(32),IN p_reason VARCHAR(255))
BEGIN
  DECLARE v_status VARCHAR(8); DECLARE v_class VARCHAR(16); DECLARE v_grade INT;
  DECLARE v_major VARCHAR(16); DECLARE v_college VARCHAR(16);
  DECLARE n_status VARCHAR(8); DECLARE n_class VARCHAR(16); DECLARE n_major VARCHAR(16);
  DECLARE n_college VARCHAR(16); DECLARE n_grade INT; DECLARE n_grad TINYINT;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  START TRANSACTION;
  SELECT enrollment_status,admin_class_id,grade,major_id,college_id INTO v_status,v_class,v_grade,v_major,v_college
  FROM student WHERE student_id=p_student FOR UPDATE;
  IF p_id IS NULL OR TRIM(p_id)='' OR p_applicant IS NULL OR TRIM(p_applicant)='' OR p_reason IS NULL OR TRIM(p_reason)='' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_INPUT: 申请编号、申请人和原因必填';
  END IF;
  CALL sp_es_resolve_status(p_student,p_type,p_target,n_status,n_class,n_major,n_college,n_grade,n_grad);
  IF EXISTS(SELECT 1 FROM es_status_request WHERE pending_student_id=p_student) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_PENDING: 已有待审核学籍申请';
  END IF;
  INSERT INTO es_status_request(request_id,student_id,change_type,old_status,old_class_id,old_grade,old_major_id,old_college_id,new_class_id,applicant,reason)
  VALUES(p_id,p_student,p_type,v_status,v_class,v_grade,v_major,v_college,p_target,p_applicant,p_reason);
  COMMIT;
END$$

DROP PROCEDURE IF EXISTS sp_es_review_status$$
CREATE PROCEDURE sp_es_review_status(IN p_id VARCHAR(16),IN p_decision VARCHAR(8),IN p_reviewer VARCHAR(32),
  IN p_comment VARCHAR(255),IN p_other_confirmed TINYINT)
BEGIN
  DECLARE v_student VARCHAR(16); DECLARE v_approval VARCHAR(8); DECLARE v_type VARCHAR(8); DECLARE v_target VARCHAR(16);
  DECLARE old_status_v VARCHAR(8); DECLARE old_class_v VARCHAR(16); DECLARE old_grade_v INT;
  DECLARE old_major_v VARCHAR(16); DECLARE old_college_v VARCHAR(16);
  DECLARE v_status VARCHAR(8); DECLARE v_class VARCHAR(16); DECLARE v_grade INT; DECLARE v_major VARCHAR(16); DECLARE v_college VARCHAR(16);
  DECLARE n_status VARCHAR(8); DECLARE n_class VARCHAR(16); DECLARE n_major VARCHAR(16);
  DECLARE n_college VARCHAR(16); DECLARE n_grade INT; DECLARE n_grad TINYINT;
  DECLARE v_earned DECIMAL(10,1); DECLARE v_required DECIMAL(5,1); DECLARE v_eligible TINYINT; DECLARE v_deferrals INT;
  DECLARE v_class_lock VARCHAR(16);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  IF p_decision IS NULL OR p_decision NOT IN ('已通过','已驳回') OR p_reviewer IS NULL OR TRIM(p_reviewer)='' OR p_comment IS NULL OR TRIM(p_comment)='' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_INPUT: 审批决定、审批人、意见必填';
  END IF;
  -- 请求归属先定位，再开启审批事务；避免等待学生锁期间提前建立旧的读取快照。
  SELECT student_id INTO v_student FROM es_status_request WHERE request_id=p_id;
  IF v_student IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_NOT_FOUND: 学籍申请不存在'; END IF;
  START TRANSACTION;
  -- 同一学生的申请与审批统一先锁学生，再锁申请，避免反向加锁。
  SELECT enrollment_status,admin_class_id,grade,major_id,college_id INTO v_status,v_class,v_grade,v_major,v_college
    FROM student WHERE student_id=v_student FOR UPDATE;
  SELECT approval_status,change_type,new_class_id,old_status,old_class_id,old_grade,old_major_id,old_college_id
    INTO v_approval,v_type,v_target,old_status_v,old_class_v,old_grade_v,old_major_v,old_college_v
  FROM es_status_request WHERE request_id=p_id AND student_id=v_student FOR UPDATE;
  IF v_approval IS NULL OR v_approval<>'待审核' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_REVIEWED: 学籍申请已处理'; END IF;
  IF p_decision='已驳回' THEN
    UPDATE es_status_request SET approval_status=p_decision,reviewer=p_reviewer,reviewed_at=NOW(),review_comment=p_comment WHERE request_id=p_id;
  ELSE
    IF v_status<>old_status_v OR v_class<>old_class_v OR v_grade<>old_grade_v OR v_major<>old_major_v OR v_college<>old_college_v THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_STALE: 学籍已变化，请驳回旧申请后重新提交';
    END IF;
    CALL sp_es_resolve_status(v_student,v_type,v_target,n_status,n_class,n_major,n_college,n_grade,n_grad);
    IF v_type='毕业' THEN
      CALL sp_es_check_graduation(v_student,v_earned,v_required,v_eligible);
      IF v_earned IS NULL OR v_required IS NULL OR v_eligible<>1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_GRAD: 专业选修学分未达标或成绩接口未接入';
      END IF;
      CALL sp_es_check_student_exam(v_student,v_deferrals);
      IF v_deferrals IS NULL OR v_deferrals>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_EXAM: 缓考待审核或考试接口未接入';
      END IF;
      IF p_other_confirmed IS NULL OR p_other_confirmed<>1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_GRAD: 教务员尚未确认其他毕业要求';
      END IF;
    END IF;
    -- 班级固定顺序加锁；以增量维护在籍计数，休学仍在籍，终止学籍扣减。
    SELECT admin_class_id INTO v_class_lock FROM admin_class WHERE admin_class_id=LEAST(v_class,n_class) FOR UPDATE;
    IF v_class<>n_class THEN
      SELECT admin_class_id INTO v_class_lock FROM admin_class WHERE admin_class_id=GREATEST(v_class,n_class) FOR UPDATE;
      UPDATE admin_class SET student_count=student_count-1 WHERE admin_class_id=v_class;
      UPDATE admin_class SET student_count=student_count+1 WHERE admin_class_id=n_class;
    ELSEIF n_status IN ('退学','肄业','已毕业') THEN
      UPDATE admin_class SET student_count=student_count-1 WHERE admin_class_id=v_class;
    END IF;
    UPDATE student SET enrollment_status=n_status,admin_class_id=n_class,major_id=n_major,college_id=n_college,
      grade=n_grade,is_graduating=n_grad WHERE student_id=v_student;
    UPDATE es_status_request SET approval_status=p_decision,reviewer=p_reviewer,reviewed_at=NOW(),review_comment=p_comment,
      result_status=n_status,result_class_id=n_class,earned_elective_credits=IF(v_type='毕业',v_earned,NULL),
      required_elective_credits=IF(v_type='毕业',v_required,NULL),other_requirements_confirmed=IF(v_type='毕业',1,NULL)
    WHERE request_id=p_id;
  END IF;
  COMMIT;
END$$

DROP PROCEDURE IF EXISTS sp_es_apply_teacher$$
CREATE PROCEDURE sp_es_apply_teacher(IN p_id VARCHAR(16),IN p_teacher VARCHAR(16),IN p_title VARCHAR(8),
  IN p_status VARCHAR(8),IN p_applicant VARCHAR(32),IN p_reason VARCHAR(255))
BEGIN
  DECLARE v_title VARCHAR(8); DECLARE v_status VARCHAR(8);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  START TRANSACTION;
  SELECT title,status INTO v_title,v_status FROM teacher WHERE teacher_id=p_teacher FOR UPDATE;
  IF v_title IS NULL OR p_title IS NULL OR p_title NOT IN ('教授','副教授','讲师','助教') OR p_status IS NULL OR p_status NOT IN ('在职','离职','退休')
    OR (p_title=v_title AND p_status=v_status) OR p_id IS NULL OR TRIM(p_id)='' OR p_reason IS NULL OR TRIM(p_reason)='' OR p_applicant IS NULL OR TRIM(p_applicant)='' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TEACHER_CHANGE: 教师、目标职称/状态或申请内容不合法';
  END IF;
  IF EXISTS(SELECT 1 FROM es_teacher_request WHERE pending_teacher_id=p_teacher) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_PENDING: 已有待审核教师申请';
  END IF;
  INSERT INTO es_teacher_request(request_id,teacher_id,old_title,old_status,new_title,new_status,applicant,reason)
  VALUES(p_id,p_teacher,v_title,v_status,p_title,p_status,p_applicant,p_reason);
  COMMIT;
END$$

DROP PROCEDURE IF EXISTS sp_es_review_teacher$$
CREATE PROCEDURE sp_es_review_teacher(IN p_id VARCHAR(16),IN p_decision VARCHAR(8),IN p_reviewer VARCHAR(32),IN p_comment VARCHAR(255))
BEGIN
  DECLARE v_teacher VARCHAR(16); DECLARE v_approval VARCHAR(8);
  DECLARE v_title VARCHAR(8); DECLARE v_status VARCHAR(8); DECLARE o_title VARCHAR(8); DECLARE o_status VARCHAR(8);
  DECLARE n_title VARCHAR(8); DECLARE n_status VARCHAR(8); DECLARE v_open_exams INT;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  IF p_decision IS NULL OR p_decision NOT IN ('已通过','已驳回') OR p_reviewer IS NULL OR TRIM(p_reviewer)='' OR p_comment IS NULL OR TRIM(p_comment)='' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_INPUT: 审批决定、审批人、意见必填';
  END IF;
  -- 先定位固定的申请归属；审批事务中先锁教师，再锁申请并核对归属。
  SELECT teacher_id INTO v_teacher FROM es_teacher_request WHERE request_id=p_id;
  IF v_teacher IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_NOT_FOUND: 教师申请不存在'; END IF;
  START TRANSACTION;
  SELECT title,status INTO v_title,v_status FROM teacher WHERE teacher_id=v_teacher FOR UPDATE;
  SELECT approval_status,old_title,old_status,new_title,new_status INTO v_approval,o_title,o_status,n_title,n_status
  FROM es_teacher_request WHERE request_id=p_id AND teacher_id=v_teacher FOR UPDATE;
  IF v_approval IS NULL OR v_approval<>'待审核' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_REVIEWED: 教师申请已处理'; END IF;
  IF p_decision='已通过' THEN
    IF v_title<>o_title OR v_status<>o_status THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_STALE: 教师信息已改变，请重新申请'; END IF;
    IF v_status='在职' AND n_status<>'在职' THEN
      IF EXISTS(SELECT 1 FROM offering_teacher ot JOIN course_offering co ON co.offering_id=ot.offering_id
        JOIN term t ON t.term_id=co.term_id WHERE ot.teacher_id=v_teacher AND t.status<>'已结束' AND co.status IN ('未开课','选课中','已开课')) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_TEACHING: 尚有未结束授课任务，须先交接';
      END IF;
      CALL sp_es_check_teacher_exam(v_teacher,v_open_exams);
      IF v_open_exams IS NULL OR v_open_exams>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='ES_EXAM: 尚有未结束考试任务或考试接口未接入';
      END IF;
    END IF;
    UPDATE teacher SET title=n_title,status=n_status WHERE teacher_id=v_teacher;
  END IF;
  UPDATE es_teacher_request SET approval_status=p_decision,reviewer=p_reviewer,reviewed_at=NOW(),review_comment=p_comment WHERE request_id=p_id;
  COMMIT;
END$$
DELIMITER ;
