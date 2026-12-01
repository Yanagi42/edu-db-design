-- 成员 D | MySQL 8.0.16+。先执行 01_base 与 02_course 的 DDL/seed。
-- 应用写入入口为公开业务存储过程。每个写入口拥有事务，须独立 CALL。
USE edu_system;
SET NAMES utf8mb4 COLLATE utf8mb4_0900_ai_ci;

CREATE TABLE thesis_topic (
    topic_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    graduation_year SMALLINT UNSIGNED NOT NULL,
    title_zh VARCHAR(200) NOT NULL,
    title_en VARCHAR(250) NOT NULL,
    description VARCHAR(1000) NOT NULL,
    topic_source VARCHAR(80) NOT NULL,
    selection_source VARCHAR(80) NOT NULL,
    discipline VARCHAR(80) NOT NULL,
    topic_type1 VARCHAR(80) NOT NULL,
    topic_type2 VARCHAR(80) NOT NULL,
    writing_language VARCHAR(40) NOT NULL,
    practice_based TINYINT(1) NOT NULL,
    research_direction VARCHAR(100) NOT NULL,
    teacher_id VARCHAR(16) NOT NULL,
    second_teacher_id VARCHAR(16) NULL,
    external_advisor VARCHAR(80) NULL,
    external_unit VARCHAR(150) NULL,
    college_id VARCHAR(16) NOT NULL,
    seat_limit SMALLINT UNSIGNED NOT NULL DEFAULT 1,
    application_limit SMALLINT UNSIGNED NOT NULL DEFAULT 3,
    review_unit VARCHAR(150) NOT NULL,
    status ENUM('待审核','已发布','已驳回','已满员') NOT NULL DEFAULT '待审核',
    reviewer_ref VARCHAR(64) NULL,
    reviewed_at DATETIME(6) NULL,
    CONSTRAINT uk_te_topic_zh UNIQUE (graduation_year, title_zh),
    CONSTRAINT uk_te_topic_en UNIQUE (graduation_year, title_en),
    -- 供选题及导师变更外键保证届别一致。
    CONSTRAINT uk_te_topic_year_id UNIQUE (graduation_year, topic_id),
    CONSTRAINT ck_te_topic_year CHECK (graduation_year BETWEEN 1900 AND 9999),
    CONSTRAINT ck_te_topic_practice CHECK (practice_based IN (0,1)),
    CONSTRAINT ck_te_topic_quota CHECK (seat_limit >= 1 AND application_limit >= seat_limit),
    CONSTRAINT ck_te_topic_titles CHECK (CHAR_LENGTH(TRIM(title_zh)) > 0 AND CHAR_LENGTH(TRIM(title_en)) > 0),
    CONSTRAINT ck_te_topic_advisors CHECK (second_teacher_id IS NULL OR second_teacher_id <> teacher_id),
    CONSTRAINT ck_te_topic_external CHECK (
        (external_advisor IS NULL AND external_unit IS NULL)
        OR (external_advisor IS NOT NULL AND external_unit IS NOT NULL)
    ),
    KEY ix_te_topic_listing (graduation_year, college_id, status),
    KEY ix_te_topic_advisor (teacher_id, graduation_year),
    KEY ix_te_topic_second (second_teacher_id),
    KEY ix_te_topic_college (college_id),
    CONSTRAINT fk_te_topic_teacher FOREIGN KEY (teacher_id) REFERENCES teacher (teacher_id),
    CONSTRAINT fk_te_topic_second FOREIGN KEY (second_teacher_id) REFERENCES teacher (teacher_id),
    CONSTRAINT fk_te_topic_college FOREIGN KEY (college_id) REFERENCES college (college_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE thesis_topic_major (
    topic_id BIGINT UNSIGNED NOT NULL,
    major_id VARCHAR(16) NOT NULL,
    PRIMARY KEY (topic_id, major_id),
    KEY ix_te_topic_major_reverse (major_id, topic_id),
    CONSTRAINT fk_te_topic_major_topic FOREIGN KEY (topic_id) REFERENCES thesis_topic (topic_id),
    CONSTRAINT fk_te_topic_major_major FOREIGN KEY (major_id) REFERENCES major (major_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE thesis_selection (
    selection_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    graduation_year SMALLINT UNSIGNED NOT NULL,
    topic_id BIGINT UNSIGNED NOT NULL,
    student_id VARCHAR(16) NOT NULL,
    status ENUM('待导师确认','已选中','未选中','已失效') NOT NULL DEFAULT '待导师确认',
    applied_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    confirmed_at DATETIME(6) NULL,
    keywords_zh VARCHAR(250) NULL,
    keywords_en VARCHAR(250) NULL,
    final_paper_uploaded TINYINT(1) NOT NULL DEFAULT 0,
    final_score DECIMAL(5,2) NULL,
    score_comment VARCHAR(1000) NULL,
    scored_at DATETIME(6) NULL,
    selected_student_id VARCHAR(16) GENERATED ALWAYS AS (
        CASE WHEN status = '已选中' THEN student_id END
    ) STORED,
    active_topic_id BIGINT UNSIGNED GENERATED ALWAYS AS (
        CASE WHEN status IN ('待导师确认','已选中') THEN topic_id END
    ) STORED,
    CONSTRAINT uk_te_selection_confirmed UNIQUE (graduation_year, selected_student_id),
    CONSTRAINT uk_te_selection_active UNIQUE (student_id, active_topic_id),
    CONSTRAINT ck_te_selection_score CHECK (
        (final_score IS NULL AND scored_at IS NULL)
        OR (final_score BETWEEN 0 AND 100 AND final_score IS NOT NULL
            AND status = '已选中' AND scored_at IS NOT NULL AND final_paper_uploaded = 1)
    ),
    CONSTRAINT ck_te_selection_upload CHECK (final_paper_uploaded IN (0,1)),
    CONSTRAINT ck_te_selection_confirmed CHECK (status <> '已选中' OR confirmed_at IS NOT NULL),
    KEY ix_te_selection_topic_fk (graduation_year, topic_id),
    KEY ix_te_selection_capacity (topic_id, status),
    KEY ix_te_selection_student (student_id, graduation_year, status),
    KEY ix_te_selection_scores (graduation_year, final_score),
    CONSTRAINT fk_te_selection_topic FOREIGN KEY (graduation_year, topic_id)
        REFERENCES thesis_topic (graduation_year, topic_id),
    CONSTRAINT fk_te_selection_student FOREIGN KEY (student_id) REFERENCES student (student_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE thesis_process_doc (
    selection_id BIGINT UNSIGNED NOT NULL,
    doc_type ENUM('任务书','开题报告','中期报告','定稿论文','查重报告') NOT NULL,
    file_uri VARCHAR(500) NULL,
    similarity_pct DECIMAL(5,2) NULL,
    submission_status ENUM('未提交','已提交') NOT NULL DEFAULT '未提交',
    submitted_at DATETIME(6) NULL,
    review_status ENUM('待审核','已通过','需修改') NOT NULL DEFAULT '待审核',
    reviewer_id VARCHAR(16) NULL,
    review_comment VARCHAR(1000) NULL,
    reviewed_at DATETIME(6) NULL,
    PRIMARY KEY (selection_id, doc_type),
    KEY ix_te_doc_reviewer (reviewer_id),
    CONSTRAINT ck_te_doc_submission CHECK (
        (submission_status = '未提交' AND file_uri IS NULL AND submitted_at IS NULL AND review_status = '待审核')
        OR (submission_status = '已提交' AND file_uri IS NOT NULL AND submitted_at IS NOT NULL)
    ),
    CONSTRAINT ck_te_doc_similarity CHECK (
        (doc_type = '查重报告' AND submission_status = '已提交'
            AND similarity_pct IS NOT NULL AND similarity_pct BETWEEN 0 AND 100)
        OR ((doc_type <> '查重报告' OR submission_status = '未提交') AND similarity_pct IS NULL)
    ),
    CONSTRAINT ck_te_doc_review CHECK (
        (review_status = '待审核' AND reviewer_id IS NULL AND reviewed_at IS NULL)
        OR (review_status IN ('已通过','需修改') AND reviewer_id IS NOT NULL AND reviewed_at IS NOT NULL)
    ),
    CONSTRAINT fk_te_doc_selection FOREIGN KEY (selection_id) REFERENCES thesis_selection (selection_id),
    CONSTRAINT fk_te_doc_teacher FOREIGN KEY (reviewer_id) REFERENCES teacher (teacher_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE thesis_title_change (
    change_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    selection_id BIGINT UNSIGNED NOT NULL,
    change_type ENUM('微调','大改') NOT NULL,
    old_title_zh VARCHAR(200) NOT NULL,
    old_title_en VARCHAR(250) NOT NULL,
    new_title_zh VARCHAR(200) NOT NULL,
    new_title_en VARCHAR(250) NOT NULL,
    reason VARCHAR(1000) NOT NULL,
    requested_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    advisor_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
    advisor_id VARCHAR(16) NULL,
    advisor_comment VARCHAR(1000) NULL,
    advisor_reviewed_at DATETIME(6) NULL,
    office_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
    office_reviewer_ref VARCHAR(64) NULL,
    office_comment VARCHAR(1000) NULL,
    office_reviewed_at DATETIME(6) NULL,
    pending_selection_id BIGINT UNSIGNED GENERATED ALWAYS AS (
        CASE WHEN advisor_status <> '已驳回' AND office_status = '待审核' THEN selection_id END
    ) STORED,
    CONSTRAINT uk_te_title_pending UNIQUE (pending_selection_id),
    CONSTRAINT ck_te_title_changed CHECK (
        old_title_zh <> new_title_zh OR old_title_en <> new_title_en
    ),
    CONSTRAINT ck_te_title_order CHECK (office_status = '待审核' OR advisor_status = '已通过'),
    KEY ix_te_title_selection (selection_id),
    KEY ix_te_title_advisor (advisor_id),
    CONSTRAINT fk_te_title_selection FOREIGN KEY (selection_id) REFERENCES thesis_selection (selection_id),
    CONSTRAINT fk_te_title_advisor FOREIGN KEY (advisor_id) REFERENCES teacher (teacher_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE thesis_advisor_change (
    change_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    old_selection_id BIGINT UNSIGNED NOT NULL,
    old_topic_id BIGINT UNSIGNED NOT NULL,
    new_topic_id BIGINT UNSIGNED NOT NULL,
    old_teacher_id VARCHAR(16) NOT NULL,
    new_teacher_id VARCHAR(16) NOT NULL,
    new_selection_id BIGINT UNSIGNED NULL,
    reason VARCHAR(1000) NOT NULL,
    requested_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    advisor_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
    advisor_comment VARCHAR(1000) NULL,
    advisor_reviewed_at DATETIME(6) NULL,
    new_topic_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
    new_teacher_comment VARCHAR(1000) NULL,
    new_teacher_reviewed_at DATETIME(6) NULL,
    office_status ENUM('待审核','已通过','已驳回') NOT NULL DEFAULT '待审核',
    office_reviewer_ref VARCHAR(64) NULL,
    office_comment VARCHAR(1000) NULL,
    office_reviewed_at DATETIME(6) NULL,
    pending_selection_id BIGINT UNSIGNED GENERATED ALWAYS AS (
        CASE WHEN advisor_status <> '已驳回' AND new_topic_status <> '已驳回'
                  AND office_status = '待审核' THEN old_selection_id END
    ) STORED,
    CONSTRAINT uk_te_advisor_pending UNIQUE (pending_selection_id),
    CONSTRAINT uk_te_advisor_new_selection UNIQUE (new_selection_id),
    CONSTRAINT ck_te_advisor_changed CHECK (old_topic_id <> new_topic_id AND old_teacher_id <> new_teacher_id),
    CONSTRAINT ck_te_advisor_order CHECK (
        (new_topic_status = '待审核' OR advisor_status = '已通过')
        AND (office_status = '待审核' OR (advisor_status = '已通过' AND new_topic_status = '已通过'))
        AND ((office_status = '已通过') = (new_selection_id IS NOT NULL))
    ),
    KEY ix_te_advisor_old_selection (old_selection_id),
    KEY ix_te_advisor_old_topic (old_topic_id),
    KEY ix_te_advisor_new_topic (new_topic_id),
    KEY ix_te_advisor_old_teacher (old_teacher_id),
    KEY ix_te_advisor_new_teacher (new_teacher_id),
    CONSTRAINT fk_te_advisor_old_selection FOREIGN KEY (old_selection_id) REFERENCES thesis_selection (selection_id),
    CONSTRAINT fk_te_advisor_new_selection FOREIGN KEY (new_selection_id) REFERENCES thesis_selection (selection_id),
    CONSTRAINT fk_te_advisor_old_topic FOREIGN KEY (old_topic_id) REFERENCES thesis_topic (topic_id),
    CONSTRAINT fk_te_advisor_new_topic FOREIGN KEY (new_topic_id) REFERENCES thesis_topic (topic_id),
    CONSTRAINT fk_te_advisor_old_teacher FOREIGN KEY (old_teacher_id) REFERENCES teacher (teacher_id),
    CONSTRAINT fk_te_advisor_new_teacher FOREIGN KEY (new_teacher_id) REFERENCES teacher (teacher_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE eval_task (
    task_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    term_id VARCHAR(16) NOT NULL,
    task_name VARCHAR(150) NOT NULL,
    start_time DATETIME(6) NOT NULL,
    end_time DATETIME(6) NOT NULL,
    status ENUM('草稿','未开始','进行中','已结束') NOT NULL DEFAULT '草稿',
    publisher_ref VARCHAR(64) NULL,
    published_at DATETIME(6) NULL,
    CONSTRAINT uk_te_eval_task_name UNIQUE (term_id, task_name),
    CONSTRAINT ck_te_eval_task_window CHECK (end_time > start_time),
    CONSTRAINT ck_te_eval_task_name CHECK (CHAR_LENGTH(TRIM(task_name)) > 0),
    CONSTRAINT fk_te_eval_task_term FOREIGN KEY (term_id) REFERENCES term (term_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE eval_indicator (
    indicator_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    task_id BIGINT UNSIGNED NOT NULL,
    item_no SMALLINT UNSIGNED NOT NULL,
    category VARCHAR(80) NOT NULL,
    prompt VARCHAR(500) NOT NULL,
    max_score DECIMAL(7,2) NOT NULL,
    weight_pct DECIMAL(6,3) NOT NULL,
    CONSTRAINT uk_te_indicator_order UNIQUE (task_id, item_no),
    CONSTRAINT ck_te_indicator_range CHECK (item_no > 0 AND max_score > 0 AND weight_pct > 0 AND weight_pct <= 100),
    CONSTRAINT ck_te_indicator_prompt CHECK (CHAR_LENGTH(TRIM(category)) > 0 AND CHAR_LENGTH(TRIM(prompt)) > 0),
    CONSTRAINT fk_te_indicator_task FOREIGN KEY (task_id) REFERENCES eval_task (task_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE eval_submission (
    submission_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    task_id BIGINT UNSIGNED NOT NULL,
    student_id VARCHAR(16) NOT NULL,
    offering_id VARCHAR(16) NOT NULL,
    teacher_id VARCHAR(16) NOT NULL,
    total_score DECIMAL(7,4) NULL,
    suggestion VARCHAR(1000) NULL,
    submitted_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    CONSTRAINT uk_te_submission_once UNIQUE (task_id, student_id, offering_id, teacher_id),
    CONSTRAINT ck_te_submission_score CHECK (total_score BETWEEN 0 AND 100),
    KEY ix_te_submission_rollup (task_id, offering_id, teacher_id, total_score),
    KEY ix_te_submission_enrollment (student_id, offering_id),
    KEY ix_te_submission_assignment (offering_id, teacher_id),
    CONSTRAINT fk_te_submission_task FOREIGN KEY (task_id) REFERENCES eval_task (task_id),
    CONSTRAINT fk_te_submission_enrollment FOREIGN KEY (student_id, offering_id)
        REFERENCES enrollment (student_id, offering_id),
    CONSTRAINT fk_te_submission_assignment FOREIGN KEY (offering_id, teacher_id)
        REFERENCES offering_teacher (offering_id, teacher_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE eval_score_detail (
    submission_id BIGINT UNSIGNED NOT NULL,
    indicator_id BIGINT UNSIGNED NOT NULL,
    score DECIMAL(7,2) NOT NULL,
    PRIMARY KEY (submission_id, indicator_id),
    KEY ix_te_detail_indicator (indicator_id, submission_id),
    CONSTRAINT ck_te_detail_score CHECK (score >= 0),
    CONSTRAINT fk_te_detail_submission FOREIGN KEY (submission_id) REFERENCES eval_submission (submission_id),
    CONSTRAINT fk_te_detail_indicator FOREIGN KEY (indicator_id) REFERENCES eval_indicator (indicator_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

DELIMITER $$

-- 内部校验，调用方锁定学生与课题后执行。空专业清单由发布入口禁止。
CREATE PROCEDURE sp_te_thesis_check_eligibility(
    IN p_student VARCHAR(16), IN p_topic BIGINT UNSIGNED, IN p_year SMALLINT UNSIGNED
)
READS SQL DATA
BEGIN
    DECLARE v_grade SMALLINT UNSIGNED;
    DECLARE v_graduating TINYINT;
    DECLARE v_status VARCHAR(10);
    DECLARE v_college VARCHAR(16);
    DECLARE v_major VARCHAR(16);
    DECLARE v_topic_college VARCHAR(16);
    SELECT grade, is_graduating, enrollment_status, college_id, major_id
      INTO v_grade, v_graduating, v_status, v_college, v_major
      FROM student WHERE student_id = p_student FOR UPDATE;
    IF v_grade IS NULL OR COALESCE(v_graduating, 0) <> 1 OR v_status <> '在读' OR v_grade + 4 <> p_year THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '学生不是本届在读毕业年级';
    END IF;
    SELECT college_id INTO v_topic_college
      FROM thesis_topic WHERE topic_id = p_topic AND graduation_year = p_year FOR UPDATE;
    IF v_topic_college IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '课题不存在或届别不一致';
    END IF;
    IF NOT (v_college <=> v_topic_college) OR NOT EXISTS (
        SELECT 1 FROM thesis_topic_major WHERE topic_id = p_topic AND major_id = v_major
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '学生不符合课题限选学院或专业';
    END IF;
END$$

-- 内部例程，持有课题锁后同步状态及初始化材料占位行。
CREATE PROCEDURE sp_te_thesis_sync_topic(IN p_topic BIGINT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_selected INT;
    SELECT COUNT(*) INTO v_selected FROM thesis_selection
     WHERE topic_id = p_topic AND status = '已选中' FOR UPDATE;
    UPDATE thesis_topic SET status = IF(v_selected >= seat_limit, '已满员', '已发布')
     WHERE topic_id = p_topic AND status IN ('已发布','已满员');
END$$

CREATE PROCEDURE sp_te_thesis_init_docs(IN p_selection BIGINT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    INSERT INTO thesis_process_doc (selection_id, doc_type) VALUES
      (p_selection,'任务书'), (p_selection,'开题报告'), (p_selection,'中期报告'),
      (p_selection,'定稿论文'), (p_selection,'查重报告');
END$$

CREATE PROCEDURE sp_te_thesis_create_topic(
    IN p_year SMALLINT UNSIGNED, IN p_title_zh VARCHAR(200), IN p_title_en VARCHAR(250),
    IN p_description VARCHAR(1000), IN p_topic_source VARCHAR(80), IN p_selection_source VARCHAR(80),
    IN p_discipline VARCHAR(80), IN p_type1 VARCHAR(80), IN p_type2 VARCHAR(80),
    IN p_language VARCHAR(40), IN p_practice TINYINT, IN p_direction VARCHAR(100),
    IN p_teacher VARCHAR(16), IN p_second_teacher VARCHAR(16),
    IN p_external_advisor VARCHAR(80), IN p_external_unit VARCHAR(150),
    IN p_college VARCHAR(16), IN p_seats SMALLINT UNSIGNED, IN p_applications SMALLINT UNSIGNED,
    IN p_review_unit VARCHAR(150), IN p_majors JSON, OUT p_topic BIGINT UNSIGNED
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_major_count INT;
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '同届中英文题目不可重复，限选专业也不可重复';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    SET p_topic = NULL;
    START TRANSACTION;
    IF p_majors IS NULL OR JSON_TYPE(p_majors) <> 'ARRAY' OR JSON_LENGTH(p_majors) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '课题至少指定一个限选专业';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM teacher WHERE teacher_id = p_teacher AND status = '在职')
       OR (p_second_teacher IS NOT NULL AND NOT EXISTS (
             SELECT 1 FROM teacher WHERE teacher_id = p_second_teacher AND status = '在职'
       )) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '指导教师须在职';
    END IF;
    INSERT INTO thesis_topic (
        graduation_year, title_zh, title_en, description, topic_source, selection_source,
        discipline, topic_type1, topic_type2, writing_language, practice_based, research_direction,
        teacher_id, second_teacher_id, external_advisor, external_unit, college_id,
        seat_limit, application_limit, review_unit
    ) VALUES (
        p_year, TRIM(p_title_zh), TRIM(p_title_en), p_description, p_topic_source, p_selection_source,
        p_discipline, p_type1, p_type2, p_language, p_practice, p_direction,
        p_teacher, p_second_teacher, p_external_advisor, p_external_unit, p_college,
        COALESCE(p_seats, 1), COALESCE(p_applications, 3), p_review_unit
    );
    SET p_topic = LAST_INSERT_ID();
    INSERT INTO thesis_topic_major (topic_id, major_id)
    SELECT p_topic, m.major_id
      FROM JSON_TABLE(p_majors, '$[*]' COLUMNS (major_id VARCHAR(64) PATH '$' ERROR ON EMPTY ERROR ON ERROR)) j
      JOIN major m ON m.major_id = j.major_id AND m.college_id = p_college;
    SET v_major_count = ROW_COUNT();
    IF v_major_count <> JSON_LENGTH(p_majors) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '限选专业不存在或不属于限选学院';
    END IF;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_review_topic(
    IN p_topic BIGINT UNSIGNED, IN p_reviewer VARCHAR(64), IN p_approve BOOLEAN
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_status VARCHAR(10);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT status INTO v_status FROM thesis_topic WHERE topic_id = p_topic FOR UPDATE;
    IF v_status IS NULL OR v_status <> '待审核' OR p_approve IS NULL OR p_approve NOT IN (0,1)
       OR COALESCE(CHAR_LENGTH(TRIM(p_reviewer)),0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '课题审核状态、操作人或决定无效';
    END IF;
    IF p_approve = 1 AND NOT EXISTS (SELECT 1 FROM thesis_topic_major WHERE topic_id = p_topic) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '发布前须设置限选专业';
    END IF;
    UPDATE thesis_topic SET status = IF(p_approve, '已发布', '已驳回'),
           reviewer_ref = p_reviewer, reviewed_at = NOW(6)
     WHERE topic_id = p_topic;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_apply(
    IN p_student VARCHAR(16), IN p_year SMALLINT UNSIGNED, IN p_topic BIGINT UNSIGNED,
    OUT p_selection BIGINT UNSIGNED
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_status VARCHAR(10);
    DECLARE v_limit SMALLINT UNSIGNED;
    DECLARE v_count INT;
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '同一学生不能重复申请同一课题';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET p_selection = NULL;
    START TRANSACTION;
    CALL sp_te_thesis_check_eligibility(p_student, p_topic, p_year);
    SELECT status, application_limit INTO v_status, v_limit
      FROM thesis_topic WHERE topic_id = p_topic;
    SELECT COUNT(*) INTO v_count FROM thesis_selection
     WHERE graduation_year = p_year AND selected_student_id = p_student FOR UPDATE;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '学生本届已有选定课题';
    END IF;
    IF v_status <> '已发布' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '课题尚未发布或指导名额已满';
    END IF;
    SELECT COUNT(*) INTO v_count FROM thesis_selection
     WHERE topic_id = p_topic AND status IN ('待导师确认','已选中') FOR UPDATE;
    IF v_count >= v_limit THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '课题已达到可报学生上限';
    END IF;
    INSERT INTO thesis_selection (graduation_year, topic_id, student_id) VALUES (p_year, p_topic, p_student);
    SET p_selection = LAST_INSERT_ID();
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_decide(
    IN p_selection BIGINT UNSIGNED, IN p_teacher VARCHAR(16), IN p_approve BOOLEAN
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_student VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_topic BIGINT UNSIGNED;
    DECLARE v_status VARCHAR(12);
    DECLARE v_topic_status VARCHAR(10);
    DECLARE v_teacher VARCHAR(16);
    DECLARE v_lock VARCHAR(16);
    DECLARE v_count INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    SELECT student_id, graduation_year, topic_id INTO v_student, v_year, v_topic
      FROM thesis_selection WHERE selection_id = p_selection;
    SELECT student_id INTO v_lock FROM student WHERE student_id = v_student FOR UPDATE;
    SELECT teacher_id, status INTO v_teacher, v_topic_status
      FROM thesis_topic WHERE topic_id = v_topic FOR UPDATE;
    SELECT status INTO v_status FROM thesis_selection WHERE selection_id = p_selection FOR UPDATE;
    IF v_status IS NULL OR v_status <> '待导师确认' OR NOT (v_teacher <=> p_teacher)
       OR p_approve IS NULL OR p_approve NOT IN (0,1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '申请状态、第一导师或确认决定无效';
    END IF;
    IF p_approve = 0 THEN
        UPDATE thesis_selection SET status = '未选中' WHERE selection_id = p_selection;
    ELSE
        CALL sp_te_thesis_check_eligibility(v_student, v_topic, v_year);
        SELECT COUNT(*) INTO v_count FROM thesis_selection
         WHERE graduation_year = v_year AND selected_student_id = v_student FOR UPDATE;
        IF v_count <> 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '学生本届已有选定课题';
        END IF;
        IF v_topic_status <> '已发布' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '课题尚未发布或指导名额已满';
        END IF;
        UPDATE thesis_selection SET status = '已选中', confirmed_at = NOW(6)
         WHERE selection_id = p_selection;
        UPDATE thesis_selection SET status = '已失效'
         WHERE student_id = v_student AND graduation_year = v_year AND status = '待导师确认';
        CALL sp_te_thesis_sync_topic(v_topic);
        CALL sp_te_thesis_init_docs(p_selection);
    END IF;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_lock_selection(
    IN p_selection BIGINT UNSIGNED,
    OUT p_student VARCHAR(16), OUT p_year SMALLINT UNSIGNED, OUT p_topic BIGINT UNSIGNED,
    OUT p_teacher VARCHAR(16), OUT p_second VARCHAR(16), OUT p_score DECIMAL(5,2)
)
READS SQL DATA
BEGIN
    DECLARE v_status VARCHAR(12);
    SELECT student_id, graduation_year, topic_id, status, final_score
      INTO p_student, p_year, p_topic, v_status, p_score
      FROM thesis_selection WHERE selection_id = p_selection FOR UPDATE;
    IF v_status IS NULL OR v_status <> '已选中' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '须存在有效的已选中指导关系';
    END IF;
    SELECT teacher_id, second_teacher_id INTO p_teacher, p_second
      FROM thesis_topic WHERE topic_id = p_topic;
END$$

CREATE PROCEDURE sp_te_thesis_submit_doc(
    IN p_selection BIGINT UNSIGNED, IN p_actor VARCHAR(16), IN p_type VARCHAR(10),
    IN p_file VARCHAR(500), IN p_similarity DECIMAL(7,2),
    IN p_keywords_zh VARCHAR(250), IN p_keywords_en VARCHAR(250)
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_student, v_teacher, v_second VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_topic BIGINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE v_prerequisite VARCHAR(10);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    CALL sp_te_thesis_lock_selection(p_selection, v_student, v_year, v_topic, v_teacher, v_second, v_score);
    IF v_score IS NOT NULL OR p_type IS NULL OR p_type NOT IN ('任务书','开题报告','中期报告','定稿论文','查重报告')
       OR COALESCE(CHAR_LENGTH(TRIM(p_file)),0) = 0 OR p_actor IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '材料类型、附件、提交人或归档状态无效';
    END IF;
    IF (p_type = '任务书' AND NOT (p_actor <=> v_teacher OR p_actor <=> v_second))
       OR (p_type <> '任务书' AND p_actor <> v_student) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '提交人无此材料的提交权限';
    END IF;
    SET v_prerequisite = CASE p_type WHEN '开题报告' THEN '任务书' WHEN '中期报告' THEN '开题报告'
        WHEN '定稿论文' THEN '中期报告' WHEN '查重报告' THEN '中期报告' END;
    IF v_prerequisite IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM thesis_process_doc WHERE selection_id = p_selection
          AND doc_type = v_prerequisite AND review_status = '已通过'
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '前置毕设材料尚未通过';
    END IF;
    IF p_type = '定稿论文' AND (COALESCE(CHAR_LENGTH(TRIM(p_keywords_zh)),0) = 0
                             OR COALESCE(CHAR_LENGTH(TRIM(p_keywords_en)),0) = 0) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '定稿论文须提供中英文关键词';
    END IF;
    UPDATE thesis_process_doc
       SET submission_status = '已提交', file_uri = p_file, similarity_pct = p_similarity, submitted_at = NOW(6),
           review_status = '待审核', reviewer_id = NULL, review_comment = NULL, reviewed_at = NULL
     WHERE selection_id = p_selection AND doc_type = p_type
       AND (submission_status = '未提交' OR review_status = '需修改');
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '材料仅可首次提交或退回后重交';
    END IF;
    IF p_type = '定稿论文' THEN
        UPDATE thesis_selection SET final_paper_uploaded = 1, keywords_zh = p_keywords_zh, keywords_en = p_keywords_en
         WHERE selection_id = p_selection;
    END IF;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_review_doc(
    IN p_selection BIGINT UNSIGNED, IN p_teacher VARCHAR(16), IN p_type VARCHAR(10),
    IN p_approve BOOLEAN, IN p_comment VARCHAR(1000)
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_student, v_teacher, v_second VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_topic BIGINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    CALL sp_te_thesis_lock_selection(p_selection, v_student, v_year, v_topic, v_teacher, v_second, v_score);
    IF v_score IS NOT NULL OR p_teacher IS NULL OR NOT (p_teacher <=> v_teacher OR p_teacher <=> v_second)
       OR p_approve IS NULL OR p_approve NOT IN (0,1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '材料审核人、决定或归档状态无效';
    END IF;
    UPDATE thesis_process_doc SET review_status = IF(p_approve, '已通过', '需修改'),
           reviewer_id = p_teacher, review_comment = p_comment, reviewed_at = NOW(6)
     WHERE selection_id = p_selection AND doc_type = p_type
       AND submission_status = '已提交' AND review_status = '待审核';
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '仅可审核已提交的待审核材料';
    END IF;
    COMMIT;
END$$

CREATE TRIGGER trg_te_selection_grade_guard
BEFORE UPDATE ON thesis_selection FOR EACH ROW
BEGIN
    IF NEW.final_score IS NOT NULL AND (
        NOT EXISTS (
            SELECT 1 FROM thesis_process_doc WHERE selection_id = OLD.selection_id
              AND doc_type = '定稿论文' AND submission_status = '已提交'
        ) OR NOT EXISTS (
            SELECT 1 FROM thesis_process_doc WHERE selection_id = OLD.selection_id
              AND doc_type = '查重报告' AND review_status = '已通过'
        )
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '须上传定稿论文并通过查重后才能录入成绩';
    END IF;
END$$

CREATE TRIGGER trg_te_selection_no_initial_grade
BEFORE INSERT ON thesis_selection FOR EACH ROW
BEGIN
    IF NEW.final_score IS NOT NULL OR NEW.final_paper_uploaded <> 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '新选题应先提交材料再录入成绩';
    END IF;
END$$

CREATE PROCEDURE sp_te_thesis_grade(
    IN p_selection BIGINT UNSIGNED, IN p_teacher VARCHAR(16),
    IN p_score DECIMAL(7,2), IN p_comment VARCHAR(1000)
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_student, v_teacher, v_second VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_topic BIGINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    CALL sp_te_thesis_lock_selection(p_selection, v_student, v_year, v_topic, v_teacher, v_second, v_score);
    IF NOT (p_teacher <=> v_teacher) OR p_score IS NULL OR p_score NOT BETWEEN 0 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '须由第一导师录入 0 到 100 的成绩';
    END IF;
    IF EXISTS (SELECT 1 FROM thesis_title_change WHERE pending_selection_id = p_selection)
       OR EXISTS (SELECT 1 FROM thesis_advisor_change WHERE pending_selection_id = p_selection) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '须先处理完毕设变更申请';
    END IF;
    UPDATE thesis_selection SET final_score = p_score, score_comment = p_comment, scored_at = NOW(6)
     WHERE selection_id = p_selection;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_request_title(
    IN p_selection BIGINT UNSIGNED, IN p_student VARCHAR(16), IN p_type VARCHAR(8),
    IN p_title_zh VARCHAR(200), IN p_title_en VARCHAR(250), IN p_reason VARCHAR(1000),
    OUT p_change BIGINT UNSIGNED
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_student, v_teacher, v_second VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_topic BIGINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    SET p_change = NULL;
    START TRANSACTION;
    CALL sp_te_thesis_lock_selection(p_selection, v_student, v_year, v_topic, v_teacher, v_second, v_score);
    IF NOT (p_student <=> v_student) OR v_score IS NOT NULL
       OR p_type IS NULL OR p_type NOT IN ('微调','大改')
       OR COALESCE(CHAR_LENGTH(TRIM(p_title_zh)),0) = 0 OR COALESCE(CHAR_LENGTH(TRIM(p_title_en)),0) = 0
       OR COALESCE(CHAR_LENGTH(TRIM(p_reason)),0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '题目变更申请内容、申请人或归档状态无效';
    END IF;
    IF EXISTS (SELECT 1 FROM thesis_title_change WHERE pending_selection_id = p_selection)
       OR EXISTS (SELECT 1 FROM thesis_advisor_change WHERE pending_selection_id = p_selection) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '存在处理中的毕设变更申请';
    END IF;
    INSERT INTO thesis_title_change
        (selection_id, change_type, old_title_zh, old_title_en, new_title_zh, new_title_en, reason)
    SELECT p_selection, p_type, title_zh, title_en, TRIM(p_title_zh), TRIM(p_title_en), p_reason
      FROM thesis_topic WHERE topic_id = v_topic;
    SET p_change = LAST_INSERT_ID();
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_review_title(
    IN p_change BIGINT UNSIGNED, IN p_stage VARCHAR(8), IN p_actor VARCHAR(64),
    IN p_approve BOOLEAN, IN p_comment VARCHAR(1000)
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_selection, v_topic BIGINT UNSIGNED;
    DECLARE v_locked_topic BIGINT UNSIGNED;
    DECLARE v_student, v_teacher, v_second VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE v_old_zh, v_current_zh, v_new_zh VARCHAR(200);
    DECLARE v_old_en, v_current_en, v_new_en VARCHAR(250);
    DECLARE v_advisor, v_office VARCHAR(8);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    SELECT c.selection_id, s.topic_id INTO v_selection, v_topic
      FROM thesis_title_change c JOIN thesis_selection s ON s.selection_id = c.selection_id
     WHERE c.change_id = p_change;
    SELECT topic_id, title_zh, title_en INTO v_locked_topic, v_current_zh, v_current_en
      FROM thesis_topic WHERE topic_id = v_topic FOR UPDATE;
    CALL sp_te_thesis_lock_selection(v_selection, v_student, v_year, v_topic, v_teacher, v_second, v_score);
    SELECT old_title_zh, old_title_en, new_title_zh, new_title_en, advisor_status, office_status
      INTO v_old_zh, v_old_en, v_new_zh, v_new_en, v_advisor, v_office
      FROM thesis_title_change WHERE change_id = p_change FOR UPDATE;
    IF v_score IS NOT NULL OR p_approve IS NULL OR p_approve NOT IN (0,1)
       OR COALESCE(CHAR_LENGTH(TRIM(p_actor)),0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '审批人、审批决定或归档状态无效';
    END IF;
    IF p_stage = '导师' AND v_advisor = '待审核' AND p_actor = v_teacher THEN
        UPDATE thesis_title_change SET advisor_status = IF(p_approve, '已通过', '已驳回'),
               advisor_id = p_actor, advisor_comment = p_comment, advisor_reviewed_at = NOW(6)
         WHERE change_id = p_change;
    ELSEIF p_stage = '教务' AND v_advisor = '已通过' AND v_office = '待审核' THEN
        IF p_approve = 1 THEN
            IF v_current_zh <> v_old_zh OR v_current_en <> v_old_en THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '原题目已变更，请驳回旧申请并重新提交';
            END IF;
            UPDATE thesis_topic SET title_zh = v_new_zh, title_en = v_new_en WHERE topic_id = v_topic;
        END IF;
        UPDATE thesis_title_change SET office_status = IF(p_approve, '已通过', '已驳回'),
               office_reviewer_ref = p_actor, office_comment = p_comment, office_reviewed_at = NOW(6)
         WHERE change_id = p_change;
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '题目变更审批节点或导师无效';
    END IF;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_request_advisor(
    IN p_selection BIGINT UNSIGNED, IN p_student VARCHAR(16), IN p_new_topic BIGINT UNSIGNED,
    IN p_reason VARCHAR(1000), OUT p_change BIGINT UNSIGNED
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_student, v_teacher, v_second, v_new_teacher VARCHAR(16);
    DECLARE v_year SMALLINT UNSIGNED;
    DECLARE v_topic BIGINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    SET p_change = NULL;
    START TRANSACTION;
    CALL sp_te_thesis_lock_selection(p_selection, v_student, v_year, v_topic, v_teacher, v_second, v_score);
    SELECT teacher_id INTO v_new_teacher FROM thesis_topic WHERE topic_id = p_new_topic AND graduation_year = v_year;
    IF NOT (p_student <=> v_student) OR v_score IS NOT NULL OR v_new_teacher IS NULL OR v_new_teacher = v_teacher
       OR COALESCE(CHAR_LENGTH(TRIM(p_reason)),0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '导师变更申请人、新课题、新导师或归档状态无效';
    END IF;
    IF EXISTS (SELECT 1 FROM thesis_title_change WHERE pending_selection_id = p_selection)
       OR EXISTS (SELECT 1 FROM thesis_advisor_change WHERE pending_selection_id = p_selection) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '存在处理中的毕设变更申请';
    END IF;
    INSERT INTO thesis_advisor_change
        (old_selection_id, old_topic_id, new_topic_id, old_teacher_id, new_teacher_id, reason)
    VALUES (p_selection, v_topic, p_new_topic, v_teacher, v_new_teacher, p_reason);
    SET p_change = LAST_INSERT_ID();
    COMMIT;
END$$

CREATE PROCEDURE sp_te_thesis_review_advisor(
    IN p_change BIGINT UNSIGNED, IN p_stage VARCHAR(8), IN p_actor VARCHAR(64),
    IN p_approve BOOLEAN, IN p_comment VARCHAR(1000)
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_selection, v_old_topic, v_new_topic, v_new_selection, v_locked_topic BIGINT UNSIGNED;
    DECLARE v_student, v_teacher, v_second, v_old_teacher, v_new_teacher, v_locked_student VARCHAR(16);
    DECLARE v_year, v_limit SMALLINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE v_advisor, v_new_topic_review, v_office, v_topic_status VARCHAR(8);
    DECLARE v_count INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    SELECT c.old_selection_id, c.old_topic_id, c.new_topic_id, s.student_id
      INTO v_selection, v_old_topic, v_new_topic, v_student
      FROM thesis_advisor_change c JOIN thesis_selection s ON s.selection_id = c.old_selection_id
     WHERE c.change_id = p_change;
    SELECT student_id INTO v_locked_student FROM student WHERE student_id = v_student FOR UPDATE;
    SELECT topic_id INTO v_locked_topic FROM thesis_topic
     WHERE topic_id = LEAST(v_old_topic, v_new_topic) FOR UPDATE;
    SELECT topic_id INTO v_locked_topic FROM thesis_topic
     WHERE topic_id = GREATEST(v_old_topic, v_new_topic) FOR UPDATE;
    CALL sp_te_thesis_lock_selection(v_selection, v_student, v_year, v_old_topic, v_teacher, v_second, v_score);
    SELECT old_teacher_id, new_teacher_id, advisor_status, new_topic_status, office_status
      INTO v_old_teacher, v_new_teacher, v_advisor, v_new_topic_review, v_office
      FROM thesis_advisor_change WHERE change_id = p_change FOR UPDATE;
    IF v_score IS NOT NULL OR p_approve IS NULL OR p_approve NOT IN (0,1)
       OR COALESCE(CHAR_LENGTH(TRIM(p_actor)),0) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '审批人、审批决定或归档状态无效';
    END IF;
    IF p_stage = '原导师' AND v_advisor = '待审核' AND p_actor = v_old_teacher THEN
        UPDATE thesis_advisor_change SET advisor_status = IF(p_approve, '已通过', '已驳回'),
               advisor_comment = p_comment, advisor_reviewed_at = NOW(6) WHERE change_id = p_change;
    ELSEIF p_stage = '新导师' AND v_advisor = '已通过' AND v_new_topic_review = '待审核' AND p_actor = v_new_teacher THEN
        UPDATE thesis_advisor_change SET new_topic_status = IF(p_approve, '已通过', '已驳回'),
               new_teacher_comment = p_comment, new_teacher_reviewed_at = NOW(6) WHERE change_id = p_change;
    ELSEIF p_stage = '教务' AND v_advisor = '已通过' AND v_new_topic_review = '已通过' AND v_office = '待审核' THEN
        IF p_approve = 1 THEN
            CALL sp_te_thesis_check_eligibility(v_student, v_new_topic, v_year);
            SELECT status, application_limit INTO v_topic_status, v_limit
              FROM thesis_topic WHERE topic_id = v_new_topic FOR UPDATE;
            IF v_topic_status <> '已发布' THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '新课题尚未发布或指导名额已满';
            END IF;
            SELECT COUNT(*) INTO v_count FROM thesis_selection
             WHERE topic_id = v_new_topic AND status IN ('待导师确认','已选中') FOR UPDATE;
            IF v_count >= v_limit THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '新课题已达到可报学生上限';
            END IF;
            UPDATE thesis_selection SET status = '已失效' WHERE selection_id = v_selection;
            INSERT INTO thesis_selection (graduation_year, topic_id, student_id, status, confirmed_at)
            VALUES (v_year, v_new_topic, v_student, '已选中', NOW(6));
            SET v_new_selection = LAST_INSERT_ID();
            CALL sp_te_thesis_init_docs(v_new_selection);
            CALL sp_te_thesis_sync_topic(v_old_topic);
            CALL sp_te_thesis_sync_topic(v_new_topic);
        END IF;
        UPDATE thesis_advisor_change SET office_status = IF(p_approve, '已通过', '已驳回'),
               office_reviewer_ref = p_actor, office_comment = p_comment, office_reviewed_at = NOW(6),
               new_selection_id = v_new_selection WHERE change_id = p_change;
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '导师变更审批节点或导师无效';
    END IF;
    COMMIT;
END$$

CREATE TRIGGER trg_te_eval_task_insert
BEFORE INSERT ON eval_task FOR EACH ROW
BEGIN
    IF NEW.status <> '草稿' OR NEW.published_at IS NOT NULL OR NEW.publisher_ref IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '新评教任务须先保存为草稿';
    END IF;
END$$

CREATE TRIGGER trg_te_eval_task_publish
BEFORE UPDATE ON eval_task FOR EACH ROW
BEGIN
    DECLARE v_count INT;
    DECLARE v_weight DECIMAL(16,3);
    DECLARE v_now DATETIME(6);
    IF OLD.status <> '草稿' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '已发布评教任务的配置不可修改';
    END IF;
    IF NEW.status <> '草稿' THEN
        SET v_now = SYSDATE(6);
        IF NEW.end_time <= NEW.start_time OR NEW.end_time < v_now THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教起止时间无效或结束时间已过';
        END IF;
        IF COALESCE(CHAR_LENGTH(TRIM(NEW.publisher_ref)),0) = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '发布须记录教务员标识';
        END IF;
        SELECT COUNT(*), COALESCE(SUM(weight_pct),0) INTO v_count, v_weight
          FROM eval_indicator WHERE task_id = OLD.task_id FOR UPDATE;
        IF v_count = 0 OR v_weight <> 100.000 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '发布前评教指标权重之和必须为 100%';
        END IF;
        SET NEW.status = IF(v_now < NEW.start_time, '未开始', '进行中');
        SET NEW.published_at = v_now;
    ELSEIF NEW.publisher_ref IS NOT NULL OR NEW.published_at IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '草稿不可写入发布信息';
    END IF;
END$$

CREATE PROCEDURE sp_te_eval_require_draft(IN p_task BIGINT UNSIGNED)
READS SQL DATA
BEGIN
    DECLARE v_status VARCHAR(8);
    SELECT status INTO v_status FROM eval_task WHERE task_id = p_task FOR SHARE;
    IF v_status IS NULL OR v_status <> '草稿' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '仅草稿任务允许维护评教指标';
    END IF;
END$$

CREATE TRIGGER trg_te_eval_indicator_insert
BEFORE INSERT ON eval_indicator FOR EACH ROW
BEGIN
    CALL sp_te_eval_require_draft(NEW.task_id);
END$$

CREATE TRIGGER trg_te_eval_indicator_update
BEFORE UPDATE ON eval_indicator FOR EACH ROW
BEGIN
    IF NEW.task_id <> OLD.task_id OR NEW.indicator_id <> OLD.indicator_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教指标归属及编号不可变更';
    END IF;
    CALL sp_te_eval_require_draft(OLD.task_id);
END$$

CREATE TRIGGER trg_te_eval_indicator_delete
BEFORE DELETE ON eval_indicator FOR EACH ROW
BEGIN
    CALL sp_te_eval_require_draft(OLD.task_id);
END$$

CREATE TRIGGER trg_te_eval_submission_insert
BEFORE INSERT ON eval_submission FOR EACH ROW
BEGIN
    DECLARE v_term, v_offering_term VARCHAR(16);
    DECLARE v_status, v_enrollment VARCHAR(8);
    DECLARE v_start, v_end, v_now DATETIME(6);
    DECLARE v_teacher VARCHAR(16);

    SELECT term_id, status, start_time, end_time INTO v_term, v_status, v_start, v_end
      FROM eval_task WHERE task_id = NEW.task_id FOR SHARE;
    SET v_now = SYSDATE(6);
    IF v_status IS NULL OR v_status = '草稿' OR v_now NOT BETWEEN v_start AND v_end THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前不在已发布任务的评教开放时段';
    END IF;
    SELECT term_id INTO v_offering_term
      FROM course_offering WHERE offering_id = NEW.offering_id FOR SHARE;
    IF NOT (v_offering_term <=> v_term) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '教学班与评教任务学期不一致';
    END IF;
    SELECT status INTO v_enrollment FROM enrollment
     WHERE student_id = NEW.student_id AND offering_id = NEW.offering_id FOR SHARE;
    IF v_enrollment IS NULL OR v_enrollment <> '已选' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '学生未有效选修该教学班';
    END IF;
    SELECT teacher_id INTO v_teacher FROM offering_teacher
     WHERE offering_id = NEW.offering_id AND teacher_id = NEW.teacher_id FOR SHARE;
    IF v_teacher IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '被评教师非本班任课教师';
    END IF;
    IF NEW.total_score IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教综合得分须由全部指标计算';
    END IF;
    SET NEW.submitted_at = v_now;
END$$

CREATE TRIGGER trg_te_eval_submission_finalize
BEFORE UPDATE ON eval_submission FOR EACH ROW
BEGIN
    DECLARE v_count, v_expected INT;
    DECLARE v_total DECIMAL(7,4);
    IF OLD.total_score IS NOT NULL OR NEW.total_score IS NULL
       OR NEW.submission_id <> OLD.submission_id OR NEW.task_id <> OLD.task_id
       OR NOT (NEW.student_id <=> OLD.student_id AND NEW.offering_id <=> OLD.offering_id
           AND NEW.teacher_id <=> OLD.teacher_id AND NEW.suggestion <=> OLD.suggestion)
       OR NEW.submitted_at <> OLD.submitted_at THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教单仅允许完成一次且身份、时间、建议不可修改';
    END IF;
    SELECT COUNT(*) INTO v_expected FROM eval_indicator WHERE task_id = OLD.task_id;
    SELECT COUNT(*), ROUND(SUM(CAST(d.score AS DECIMAL(14,8)) * i.weight_pct / i.max_score),4)
      INTO v_count, v_total
      FROM eval_score_detail d JOIN eval_indicator i ON i.indicator_id = d.indicator_id AND i.task_id = OLD.task_id
     WHERE d.submission_id = OLD.submission_id;
    IF v_count = 0 OR v_count <> v_expected THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '每个评教指标须且只能评分一次';
    END IF;
    SET NEW.total_score = v_total;
END$$

CREATE TRIGGER trg_te_eval_detail_insert
BEFORE INSERT ON eval_score_detail FOR EACH ROW
BEGIN
    DECLARE v_task, v_indicator_task BIGINT UNSIGNED;
    DECLARE v_total DECIMAL(7,4);
    DECLARE v_max DECIMAL(7,2);
    SELECT task_id, total_score INTO v_task, v_total
      FROM eval_submission WHERE submission_id = NEW.submission_id FOR UPDATE;
    SELECT task_id, max_score INTO v_indicator_task, v_max
      FROM eval_indicator WHERE indicator_id = NEW.indicator_id;
    IF v_task IS NULL OR v_total IS NOT NULL OR NOT (v_task <=> v_indicator_task) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教单已完成或指标与评教单任务不一致';
    END IF;
    IF NEW.score IS NULL OR NEW.score NOT BETWEEN 0 AND v_max THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '指标分值超出允许范围';
    END IF;
END$$

CREATE TRIGGER trg_te_eval_detail_update
BEFORE UPDATE ON eval_score_detail FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '逐项评教得分提交后不可修改'$$

CREATE TRIGGER trg_te_eval_detail_delete
BEFORE DELETE ON eval_score_detail FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '逐项评教得分提交后不可删除'$$

CREATE PROCEDURE sp_te_eval_create_task(
    IN p_term VARCHAR(16), IN p_name VARCHAR(150),
    IN p_start DATETIME(6), IN p_end DATETIME(6), OUT p_task BIGINT UNSIGNED
)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET p_task = NULL;
    START TRANSACTION;
    INSERT INTO eval_task (term_id, task_name, start_time, end_time)
    VALUES (p_term, p_name, p_start, p_end);
    SET p_task = LAST_INSERT_ID();
    COMMIT;
END$$

CREATE PROCEDURE sp_te_eval_save_indicator(
    IN p_task BIGINT UNSIGNED, IN p_item SMALLINT UNSIGNED,
    IN p_category VARCHAR(80), IN p_prompt VARCHAR(500),
    IN p_max DECIMAL(7,2), IN p_weight DECIMAL(6,3)
)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    INSERT INTO eval_indicator (task_id, item_no, category, prompt, max_score, weight_pct)
    VALUES (p_task, p_item, p_category, p_prompt, p_max, p_weight)
    ON DUPLICATE KEY UPDATE category = p_category, prompt = p_prompt,
        max_score = p_max, weight_pct = p_weight;
    COMMIT;
END$$

CREATE PROCEDURE sp_te_eval_publish(IN p_task BIGINT UNSIGNED, IN p_publisher VARCHAR(64))
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    UPDATE eval_task SET status = '未开始', publisher_ref = p_publisher
     WHERE task_id = p_task AND status = '草稿';
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教任务不存在或已经发布';
    END IF;
    COMMIT;
END$$

-- p_ratings: [{"teacher_id":"T001","scores":{"1":9,"2":18},"suggestion":"可选建议"}]
-- 每个 scores 对象使用本任务指标序号作为键，支持单教师或合讲教师批量提交。
CREATE PROCEDURE sp_te_eval_submit(
    IN p_task BIGINT UNSIGNED, IN p_student VARCHAR(16), IN p_offering VARCHAR(16), IN p_ratings JSON
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_pos, v_expected, v_valid INT DEFAULT 0;
    DECLARE v_rating, v_scores, v_teacher, v_suggestion JSON;
    DECLARE v_submission BIGINT UNSIGNED;
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '同一学生不可重复评价本任务本教学班的同一教师';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;
    IF p_ratings IS NULL OR JSON_TYPE(p_ratings) <> 'ARRAY' OR JSON_LENGTH(p_ratings) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教数据须为非空教师评分数组';
    END IF;
    WHILE v_pos < JSON_LENGTH(p_ratings) DO
        SET v_rating = JSON_EXTRACT(p_ratings, CONCAT('$[', v_pos, ']'));
        SET v_teacher = JSON_EXTRACT(v_rating, '$.teacher_id');
        SET v_scores = JSON_EXTRACT(v_rating, '$.scores');
        SET v_suggestion = JSON_EXTRACT(v_rating, '$.suggestion');
        IF COALESCE(JSON_TYPE(v_teacher), '') <> 'STRING' OR CHAR_LENGTH(JSON_UNQUOTE(v_teacher)) NOT BETWEEN 1 AND 16
           OR COALESCE(JSON_TYPE(v_scores), '') <> 'OBJECT'
           OR COALESCE(JSON_TYPE(v_suggestion), 'NULL') NOT IN ('NULL','STRING')
           OR (JSON_TYPE(v_suggestion) = 'STRING' AND CHAR_LENGTH(JSON_UNQUOTE(v_suggestion)) > 1000) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '评教教师、指标得分对象或文字建议格式无效';
        END IF;

        INSERT INTO eval_submission (task_id, student_id, offering_id, teacher_id, suggestion)
        VALUES (p_task, p_student, p_offering, JSON_UNQUOTE(v_teacher),
                CASE WHEN JSON_TYPE(v_suggestion) = 'STRING' THEN NULLIF(TRIM(JSON_UNQUOTE(v_suggestion)), '') END);
        SET v_submission = LAST_INSERT_ID();

        SELECT COUNT(*), COUNT(CASE
                 WHEN JSON_TYPE(j.value_json) IN ('INTEGER','UNSIGNED INTEGER','DOUBLE','DECIMAL')
                 THEN CASE WHEN (JSON_UNQUOTE(j.value_json) + 0e0) BETWEEN 0 AND j.max_score THEN 1 END
               END) INTO v_expected, v_valid
          FROM (
            SELECT max_score, JSON_EXTRACT(v_scores, CONCAT('$."', item_no, '"')) AS value_json
              FROM eval_indicator WHERE task_id = p_task
          ) j;
        IF JSON_LENGTH(v_scores) <> v_expected OR v_expected = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '每个评教指标须且只能评分一次';
        END IF;
        IF v_valid <> v_expected THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '缺少评教指标或指标分值超出允许范围';
        END IF;
        INSERT INTO eval_score_detail (submission_id, indicator_id, score)
        SELECT v_submission, indicator_id,
               CAST(JSON_UNQUOTE(JSON_EXTRACT(v_scores, CONCAT('$."', item_no, '"'))) AS DECIMAL(7,2))
          FROM eval_indicator WHERE task_id = p_task;
        -- 写入动作触发完整性检查和计算，传入的值不会作为成绩保存。
        UPDATE eval_submission SET total_score = 0 WHERE submission_id = v_submission;
        SET v_pos = v_pos + 1;
    END WHILE;
    COMMIT;
END$$

DELIMITER ;

CREATE SQL SECURITY DEFINER VIEW v_te_thesis_unselected AS
SELECT s.grade AS enrollment_grade, s.grade + 4 AS graduation_year, s.student_id, s.student_name,
       s.college_id, c.college_name, s.major_id, m.major_name, s.admin_class_id, ac.class_name
  FROM student s JOIN college c ON c.college_id = s.college_id
  JOIN major m ON m.major_id = s.major_id
  JOIN admin_class ac ON ac.admin_class_id = s.admin_class_id
 WHERE s.is_graduating = 1 AND s.enrollment_status = '在读'
   AND NOT EXISTS (
       SELECT 1 FROM thesis_selection x
        WHERE x.graduation_year = s.grade + 4 AND x.selected_student_id = s.student_id
   );

CREATE SQL SECURITY DEFINER VIEW v_te_thesis_high_scores AS
SELECT x.graduation_year, x.student_id, s.student_name, c.college_id, c.college_name,
       m.major_id, m.major_name, t.topic_id, t.title_zh, t.title_en,
       t.teacher_id, a.teacher_name, x.final_score, x.score_comment, x.scored_at
  FROM thesis_selection x JOIN student s ON s.student_id = x.student_id
  JOIN college c ON c.college_id = s.college_id
  JOIN major m ON m.major_id = s.major_id
  JOIN thesis_topic t ON t.topic_id = x.topic_id
  JOIN teacher a ON a.teacher_id = t.teacher_id
 WHERE x.status = '已选中' AND x.final_score >= 90;

CREATE SQL SECURITY DEFINER VIEW v_te_eval_task_status AS
SELECT task_id, term_id, task_name, start_time, end_time, publisher_ref, published_at,
       CASE WHEN status = '草稿' THEN '草稿' WHEN SYSDATE(6) < start_time THEN '未开始'
            WHEN SYSDATE(6) <= end_time THEN '进行中' ELSE '已结束' END AS status
  FROM eval_task;

-- 当前有效选课口径用于分子和分母，统计视图只接收完整评教。
CREATE SQL SECURITY DEFINER VIEW v_te_eval_valid_submission AS
SELECT s.submission_id, s.task_id, s.offering_id, s.teacher_id, s.total_score, s.suggestion
  FROM eval_submission s JOIN enrollment e
    ON e.student_id = s.student_id AND e.offering_id = s.offering_id
 WHERE s.total_score IS NOT NULL AND e.status = '已选';

CREATE SQL SECURITY DEFINER VIEW v_te_eval_anonymous_comments AS
SELECT s.task_id, t.term_id, s.offering_id, o.course_id, c.course_name, s.teacher_id, s.suggestion
  FROM v_te_eval_valid_submission s JOIN eval_task t ON t.task_id = s.task_id
  JOIN course_offering o ON o.offering_id = s.offering_id
  JOIN course c ON c.course_id = o.course_id
 WHERE s.suggestion IS NOT NULL AND CHAR_LENGTH(TRIM(s.suggestion)) > 0;

CREATE SQL SECURITY DEFINER VIEW v_te_eval_offering_result AS
SELECT t.term_id, t.task_id, o.offering_id, c.course_id, c.course_name, c.college_id AS course_college_id,
       ot.teacher_id, COALESCE(s.sample_count,0) AS sample_count,
       COALESCE(e.eligible_count,0) AS eligible_count, COALESCE(s.score_sum,0) AS score_sum,
       ROUND(s.score_sum / NULLIF(s.sample_count,0),2) AS avg_score,
       ROUND(100.0 * COALESCE(s.sample_count,0) / NULLIF(e.eligible_count,0),2) AS participation_pct
  FROM eval_task t JOIN course_offering o ON o.term_id = t.term_id
  JOIN course c ON c.course_id = o.course_id
  JOIN offering_teacher ot ON ot.offering_id = o.offering_id
  LEFT JOIN (
      SELECT offering_id, COUNT(*) AS eligible_count FROM enrollment WHERE status = '已选' GROUP BY offering_id
  ) e ON e.offering_id = o.offering_id
  LEFT JOIN (
      SELECT task_id, offering_id, teacher_id, COUNT(*) AS sample_count, SUM(total_score) AS score_sum
        FROM v_te_eval_valid_submission GROUP BY task_id, offering_id, teacher_id
  ) s ON s.task_id = t.task_id AND s.offering_id = o.offering_id AND s.teacher_id = ot.teacher_id
 WHERE t.status <> '草稿' AND t.start_time <= SYSDATE(6);

CREATE SQL SECURITY DEFINER VIEW v_te_eval_indicator_result AS
SELECT r.term_id, r.task_id, r.offering_id, r.course_id, r.course_name, r.teacher_id,
       i.item_no, i.category, i.prompt, i.max_score, i.weight_pct, a.avg_item_score,
       COALESCE(a.item_samples,0) AS item_samples, r.eligible_count,
       r.participation_pct, r.avg_score AS offering_avg_score
  FROM v_te_eval_offering_result r JOIN eval_indicator i ON i.task_id = r.task_id
  LEFT JOIN (
      SELECT s.task_id, s.offering_id, s.teacher_id, d.indicator_id,
             ROUND(AVG(d.score),2) AS avg_item_score, COUNT(*) AS item_samples
        FROM v_te_eval_valid_submission s JOIN eval_score_detail d ON d.submission_id = s.submission_id
       GROUP BY s.task_id, s.offering_id, s.teacher_id, d.indicator_id
  ) a ON a.task_id = r.task_id AND a.offering_id = r.offering_id
     AND a.teacher_id = r.teacher_id AND a.indicator_id = i.indicator_id;

CREATE SQL SECURITY DEFINER VIEW v_te_eval_course_result AS
WITH course_rollup AS (
    SELECT o.term_id, ot.teacher_id, c.course_id, c.course_name, c.college_id AS course_college_id,
           COALESCE(SUM(r.sample_count),0) AS sample_count,
           COALESCE(SUM(r.eligible_count),0) AS eligible_count,
           SUM(r.score_sum) / NULLIF(SUM(r.sample_count),0) AS score_raw
      FROM course_offering o JOIN offering_teacher ot ON ot.offering_id = o.offering_id
      JOIN course c ON c.course_id = o.course_id
      LEFT JOIN v_te_eval_offering_result r ON r.offering_id = o.offering_id AND r.teacher_id = ot.teacher_id
     GROUP BY o.term_id, ot.teacher_id, c.course_id, c.course_name, c.college_id
), course_ranks AS (
    SELECT course_rollup.*,
           CASE WHEN sample_count > 0 THEN RANK() OVER (PARTITION BY term_id ORDER BY score_raw DESC) END AS school_rank,
           CASE WHEN sample_count > 0 THEN RANK() OVER (
               PARTITION BY term_id, course_college_id ORDER BY score_raw DESC
           ) END AS college_rank,
           COUNT(score_raw) OVER (PARTITION BY term_id) AS school_course_count,
           COUNT(score_raw) OVER (PARTITION BY term_id, course_college_id) AS college_course_count
      FROM course_rollup
)
SELECT term_id, teacher_id, course_id, course_name, course_college_id, sample_count, eligible_count,
       score_raw, ROUND(score_raw,2) AS avg_score,
       ROUND(100.0 * sample_count / NULLIF(eligible_count,0),2) AS participation_pct,
       school_rank, college_rank, school_course_count, college_course_count,
       ROUND(100.0 * school_rank / NULLIF(school_course_count,0),2) AS school_rank_pct,
       ROUND(100.0 * college_rank / NULLIF(college_course_count,0),2) AS college_rank_pct
  FROM course_ranks;

CREATE SQL SECURITY DEFINER VIEW v_te_eval_teacher_result AS
WITH teacher_rollup AS (
    SELECT o.term_id, a.teacher_id, a.teacher_name, a.college_id, c.college_name,
           COALESCE(SUM(o.sample_count),0) AS sample_count,
           COALESCE(SUM(o.eligible_count),0) AS eligible_count,
           SUM(o.score_sum) / NULLIF(SUM(o.sample_count),0) AS score_raw
      FROM v_te_eval_offering_result o JOIN teacher a ON a.teacher_id = o.teacher_id
      JOIN college c ON c.college_id = a.college_id
     GROUP BY o.term_id, a.teacher_id, a.teacher_name, a.college_id, c.college_name
), teacher_ranks AS (
    SELECT teacher_rollup.*,
           CASE WHEN sample_count > 0 THEN RANK() OVER (PARTITION BY term_id ORDER BY score_raw DESC) END AS school_rank,
           CASE WHEN sample_count > 0 THEN RANK() OVER (
               PARTITION BY term_id, college_id ORDER BY score_raw DESC
           ) END AS college_rank,
           COUNT(score_raw) OVER (PARTITION BY term_id) AS school_teacher_count,
           COUNT(score_raw) OVER (PARTITION BY term_id, college_id) AS college_teacher_count
      FROM teacher_rollup
)
SELECT term_id, teacher_id, teacher_name, college_id, college_name, sample_count, eligible_count,
       score_raw, ROUND(score_raw,2) AS avg_score,
       ROUND(100.0 * sample_count / NULLIF(eligible_count,0),2) AS participation_pct,
       school_rank, college_rank, school_teacher_count, college_teacher_count,
       ROUND(100.0 * school_rank / NULLIF(school_teacher_count,0),2) AS school_rank_pct,
       ROUND(100.0 * college_rank / NULLIF(college_teacher_count,0),2) AS college_rank_pct
  FROM teacher_ranks;

CREATE SQL SECURITY DEFINER VIEW v_te_eval_bottom_10 AS
WITH bottom_ranks AS (
    SELECT r.*, ROW_NUMBER() OVER (PARTITION BY term_id ORDER BY score_raw, teacher_id) AS bottom_rank
      FROM v_te_eval_teacher_result r WHERE sample_count > 0
)
SELECT term_id, teacher_id, teacher_name, college_id, college_name, avg_score, sample_count,
       eligible_count, participation_pct, school_teacher_count, school_rank, school_rank_pct,
       college_rank, college_rank_pct, bottom_rank,
       ROUND(100.0 * bottom_rank / school_teacher_count,2) AS bottom_rank_pct
  FROM bottom_ranks
 WHERE bottom_rank <= CEIL(school_teacher_count * 0.1);
