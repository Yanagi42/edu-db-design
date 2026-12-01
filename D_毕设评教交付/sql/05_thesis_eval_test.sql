-- 成员 D | 每次在刚完成本模块 seed 的环境运行。成功操作会保留供验收截图。
USE edu_system;
SET NAMES utf8mb4 COLLATE utf8mb4_0900_ai_ci;

DELIMITER $$
CREATE PROCEDURE sp_te_test_assert(IN p_label VARCHAR(160), IN p_ok BOOLEAN)
BEGIN
    SELECT p_label AS test_case, IF(p_ok, 'PASS', 'FAIL') AS result;
    IF COALESCE(p_ok,0) <> 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = p_label;
    END IF;
END$$

CREATE PROCEDURE sp_te_test_expect_error(
    IN p_label VARCHAR(160), IN p_sql TEXT, IN p_errno INT, IN p_message_contains VARCHAR(150)
)
BEGIN
    DECLARE v_errno INT DEFAULT 0;
    DECLARE v_conditions INT;
    DECLARE v_message TEXT;
    SET @te_test_sql = p_sql;
    PREPARE te_expected_statement FROM @te_test_sql;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET STACKED DIAGNOSTICS v_conditions = NUMBER;
            GET STACKED DIAGNOSTICS CONDITION v_conditions v_errno = MYSQL_ERRNO, v_message = MESSAGE_TEXT;
        END;
        EXECUTE te_expected_statement;
    END;
    DEALLOCATE PREPARE te_expected_statement;
    SELECT p_label AS test_case,
           IF(v_errno = p_errno AND (p_message_contains IS NULL OR LOCATE(p_message_contains,v_message) > 0),
              'PASS','FAIL') AS result,
           v_errno AS actual_error, v_message AS actual_message;
    IF v_errno <> p_errno OR (p_message_contains IS NOT NULL AND COALESCE(LOCATE(p_message_contains,v_message),0) = 0) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = p_label;
    END IF;
END$$
DELIMITER ;

SET @te_main_task = (SELECT task_id FROM eval_task WHERE term_id = '2026-1' AND task_name = '2026-1 学生评教');
CALL sp_te_test_assert('种子基线：22 人已定题、8 人未定题、12 位教师有样本',
  (SELECT COUNT(*) FROM thesis_selection WHERE graduation_year = 2027 AND status = '已选中') = 22
  AND (SELECT COUNT(*) FROM v_te_thesis_unselected WHERE enrollment_grade = 2023) = 8
  AND (SELECT COUNT(*) FROM v_te_eval_teacher_result WHERE term_id = '2026-1' AND sample_count > 0) = 12);

-- Test 1 | 教师出题及教务审核，同届中英文重题、可报上限不足分别拦截。
CALL sp_te_thesis_create_topic(2027,'校园数据质量巡检平台','Campus Data Quality Monitoring',
    '设计数据质量规则，并实现异常巡检。','教学实践','导师拟题','工学','设计','应用研究',
    '中文',1,'数据质量','T001','T003',NULL,NULL,'COL01',1,2,'计算机学院',
    JSON_ARRAY('MAJ01','MAJ02'),@te_topic);
CALL sp_te_test_assert('Test 1 教师出题保存待审核记录',
    (SELECT status = '待审核' FROM thesis_topic WHERE topic_id = @te_topic));
CALL sp_te_thesis_review_topic(@te_topic,'OFFICE-THESIS',1);
CALL sp_te_test_expect_error('Test 1 同届中文重题拦截',
    'CALL sp_te_thesis_create_topic(2027,''校园数据质量巡检平台'',''Another English Title'',''说明'',''教学实践'',''导师拟题'',''工学'',''设计'',''应用研究'',''中文'',1,''数据质量'',''T001'',NULL,NULL,NULL,''COL01'',1,2,''计算机学院'',JSON_ARRAY(''MAJ01''),@te_discard)',
    1644,'同届');
CALL sp_te_test_expect_error('Test 1 同届英文重题拦截',
    'CALL sp_te_thesis_create_topic(2027,''另一中文课题'',''Campus Data Quality Monitoring'',''说明'',''教学实践'',''导师拟题'',''工学'',''设计'',''应用研究'',''中文'',1,''数据质量'',''T001'',NULL,NULL,NULL,''COL01'',1,2,''计算机学院'',JSON_ARRAY(''MAJ01''),@te_discard)',
    1644,'同届');
CALL sp_te_test_expect_error('Test 1 可报上限低于限选人数',
    'CALL sp_te_thesis_create_topic(2027,''数量约束例题'',''Invalid Quota Example'',''说明'',''教学实践'',''导师拟题'',''工学'',''设计'',''应用研究'',''中文'',1,''数据质量'',''T001'',NULL,NULL,NULL,''COL01'',2,1,''计算机学院'',JSON_ARRAY(''MAJ01''),@te_discard)',
    3819,'ck_te_topic_quota');
CALL sp_te_test_expect_error('Test 1 跨学院专业配置失败后回滚课题',
    'CALL sp_te_thesis_create_topic(2027,''专业配置回滚例题'',''Invalid Major Rollback'',''说明'',''教学实践'',''导师拟题'',''工学'',''设计'',''应用研究'',''中文'',1,''数据质量'',''T001'',NULL,NULL,NULL,''COL01'',1,2,''计算机学院'',JSON_ARRAY(''MAJ01'',''MAJ03''),@te_discard)',
    1644,'不属于限选学院');
CALL sp_te_test_assert('Test 1 失败出题没有残留',
    NOT EXISTS(SELECT 1 FROM thesis_topic WHERE title_en = 'Invalid Major Rollback'));
SELECT t.topic_id, t.graduation_year, t.title_zh, t.title_en, t.teacher_id, t.status,
       t.seat_limit, t.application_limit, GROUP_CONCAT(m.major_id ORDER BY m.major_id) AS allowed_majors
  FROM thesis_topic t JOIN thesis_topic_major m ON m.topic_id = t.topic_id
 WHERE t.topic_id = @te_topic
 GROUP BY t.topic_id, t.graduation_year, t.title_zh, t.title_en, t.teacher_id, t.status, t.seat_limit, t.application_limit;

-- Test 2 | 学生申请与导师双选，超报名上限、满员和重复定题分别拦截。
CALL sp_te_thesis_create_topic(2027,'校园信息发布链路可靠性分析','Reliability of Campus Information Delivery',
    '对比不同发布架构的告警与重试机制。','教学实践','导师拟题','工学','设计','应用研究',
    '中文',1,'可靠性分析','T002',NULL,NULL,NULL,'COL01',1,3,'计算机学院',JSON_ARRAY('MAJ01'),@te_other_topic);
CALL sp_te_thesis_review_topic(@te_other_topic,'OFFICE-THESIS',1);
CALL sp_te_test_expect_error('Test 2 非毕业年级拦截',
    'CALL sp_te_thesis_apply(''S011'',2027,@te_topic,@te_discard)',1644,'不是本届在读毕业年级');
CALL sp_te_test_expect_error('Test 2 同学院其他专业也受限选约束',
    'CALL sp_te_thesis_apply(''S029'',2027,@te_other_topic,@te_discard)',1644,'不符合课题限选');
CALL sp_te_thesis_apply('S009',2027,@te_topic,@te_selection);
CALL sp_te_thesis_apply('S009',2027,@te_other_topic,@te_other_selection);
CALL sp_te_thesis_apply('S010',2027,@te_topic,@te_waiting_selection);
CALL sp_te_test_expect_error('Test 2 超过可报上限拦截',
    'CALL sp_te_thesis_apply(''S029'',2027,@te_topic,@te_discard)',1644,'可报学生上限');
CALL sp_te_test_expect_error('Test 2 其他教师不能代确认',
    'CALL sp_te_thesis_decide(@te_selection,''T002'',1)',1644,'第一导师');
CALL sp_te_thesis_decide(@te_selection,'T001',1);
CALL sp_te_test_expect_error('Test 2 课题满员后第二个确认被拒绝',
    'CALL sp_te_thesis_decide(@te_waiting_selection,''T001'',1)',1644,'指导名额已满');
CALL sp_te_test_expect_error('Test 2 已选中学生再次申请被拒绝',
    'CALL sp_te_thesis_apply(''S009'',2027,@te_other_topic,@te_discard)',1644,'本届已有选定课题');
CALL sp_te_test_expect_error('Test 2 自动失效的申请不能再次确认',
    'CALL sp_te_thesis_decide(@te_other_selection,''T002'',1)',1644,'申请状态');
CALL sp_te_thesis_decide(@te_waiting_selection,'T001',0);
CALL sp_te_test_assert('Test 2 唯一已选中记录、同届申请失效、课题满员及导师拒绝',
    (SELECT COUNT(*) FROM thesis_selection WHERE graduation_year = 2027 AND selected_student_id = 'S009') = 1
    AND (SELECT status = '已失效' FROM thesis_selection WHERE selection_id = @te_other_selection)
    AND (SELECT status = '未选中' FROM thesis_selection WHERE selection_id = @te_waiting_selection)
    AND (SELECT status = '已满员' FROM thesis_topic WHERE topic_id = @te_topic));
SELECT s.student_id, x.selection_id, t.title_zh, t.teacher_id, x.status, x.applied_at, x.confirmed_at
  FROM thesis_selection x JOIN student s ON s.student_id = x.student_id
  JOIN thesis_topic t ON t.topic_id = x.topic_id
 WHERE x.selection_id IN (@te_selection,@te_other_selection,@te_waiting_selection)
 ORDER BY x.selection_id;

-- Test 3 | 2023 级在读毕业生未定题名单。
CALL sp_te_test_assert('Test 3 未定题名单共 7 人，包含被拒绝的 S010',
    (SELECT COUNT(*) FROM v_te_thesis_unselected WHERE enrollment_grade = 2023) = 7
    AND EXISTS(SELECT 1 FROM v_te_thesis_unselected WHERE enrollment_grade = 2023 AND student_id = 'S010')
    AND NOT EXISTS(SELECT 1 FROM v_te_thesis_unselected WHERE enrollment_grade = 2023 AND student_id = 'S009'));
SELECT * FROM v_te_thesis_unselected WHERE enrollment_grade = 2023
 ORDER BY college_id, major_id, student_id;

-- Test 4 | 教务员按成绩降序查看优秀学生，90 分按含边界处理。
CALL sp_te_test_expect_error('Test 4 缺少定稿论文或查重通过记录时禁止评定成绩',
    'CALL sp_te_thesis_grade(@te_selection,''T001'',93,''验收'')',1644,'须上传定稿论文并通过查重');
CALL sp_te_test_assert('Test 4 五位优秀学生，包含 90.00 且排除 89.99',
    (SELECT COUNT(*) FROM v_te_thesis_high_scores WHERE graduation_year = 2027) = 5
    AND EXISTS(SELECT 1 FROM v_te_thesis_high_scores WHERE graduation_year = 2027 AND student_id = 'S005' AND final_score = 90)
    AND NOT EXISTS(SELECT 1 FROM v_te_thesis_high_scores WHERE graduation_year = 2027 AND student_id = 'S025'));
SELECT * FROM v_te_thesis_high_scores WHERE graduation_year = 2027 ORDER BY final_score DESC, student_id;

-- Test 5 | 教务员创建草稿，设置时段及指标。权重修正后发布未来任务。
SET @te_now = NOW(6);
CALL sp_te_test_expect_error('Test 5 截止时间等于开始时间被拒绝',
    'CALL sp_te_eval_create_task(''2026-1'',''无效时间窗'',@te_now,@te_now,@te_discard)',3819,'ck_te_eval_task_window');
CALL sp_te_eval_create_task('2026-1','评教发布验收任务',@te_now + INTERVAL 7 DAY,@te_now + INTERVAL 14 DAY,@te_future_task);
CALL sp_te_eval_save_indicator(@te_future_task,1,'教学准备','课程材料是否准备充分',10,45);
CALL sp_te_eval_save_indicator(@te_future_task,2,'教学反馈','教师反馈是否及时',20,50);
CALL sp_te_test_expect_error('Test 5 权重和为 95% 时禁止发布',
    'CALL sp_te_eval_publish(@te_future_task,''OFFICE-EVAL'')',1644,'权重之和');
CALL sp_te_test_assert('Test 5 权重错误回滚发布信息',
    (SELECT status = '草稿' AND published_at IS NULL AND publisher_ref IS NULL
       FROM eval_task WHERE task_id = @te_future_task));
CALL sp_te_eval_save_indicator(@te_future_task,2,'教学反馈','教师反馈是否及时',20,55);
CALL sp_te_eval_publish(@te_future_task,'OFFICE-EVAL');
CALL sp_te_test_expect_error('Test 5 已发布指标不可改写',
    'CALL sp_te_eval_save_indicator(@te_future_task,2,''教学反馈'',''改题'',20,60)',1644,'仅草稿任务');
CALL sp_te_test_assert('Test 5 两题权重合计 100%，有效状态为未开始',
    (SELECT status = '未开始' AND publisher_ref = 'OFFICE-EVAL' FROM v_te_eval_task_status WHERE task_id = @te_future_task)
    AND (SELECT COUNT(*) = 2 AND SUM(weight_pct) = 100 FROM eval_indicator WHERE task_id = @te_future_task));
SELECT t.task_id, t.term_id, t.task_name, t.start_time, t.end_time, t.status, t.publisher_ref,
       i.item_no, i.category, i.prompt, i.max_score, i.weight_pct
  FROM v_te_eval_task_status t JOIN eval_indicator i ON i.task_id = t.task_id
 WHERE t.task_id = @te_future_task ORDER BY i.item_no;

-- Test 6 | 合讲教学班 O007 的 T001、T002 在一次事务中分别评分。
SET @te_rating_t1 = JSON_OBJECT('teacher_id','T001','scores',JSON_OBJECT('1',9.8,'2',19.6,'3',4.9),
                                'suggestion','建议增加聚簇索引与普通索引的实验对照。');
SET @te_rating_t2 = JSON_OBJECT('teacher_id','T002','scores',JSON_OBJECT('1',8.6,'2',17.6,'3',4.4),
                                'suggestion','希望加入更多并发读写练习。');
SET @te_bad_rating = JSON_OBJECT('teacher_id','T002','scores',JSON_OBJECT('1',10.01,'2',18,'3',4.5));
SET @te_outsider = JSON_SET(@te_rating_t1,'$.teacher_id','T003');
SET @te_withdrawn_rating = JSON_SET(@te_rating_t1,'$.teacher_id','T017');
SET @te_missing_score = JSON_REMOVE(@te_rating_t1,'$.scores."3"');
CALL sp_te_test_assert('Test 6 合讲样本 S019、S020 尚未提交',
    NOT EXISTS(SELECT 1 FROM eval_submission
                WHERE task_id = @te_main_task AND offering_id = 'O007' AND student_id IN ('S019','S020')));
CALL sp_te_eval_submit(@te_main_task,'S019','O007',JSON_ARRAY(CAST(@te_rating_t1 AS JSON),CAST(@te_rating_t2 AS JSON)));
CALL sp_te_test_assert('Test 6 S019 两份评教均保存完整且加权分正确',
    (SELECT COUNT(*) FROM eval_submission
      WHERE task_id = @te_main_task AND student_id = 'S019' AND offering_id = 'O007'
        AND ((teacher_id = 'T001' AND total_score = 98.0000) OR (teacher_id = 'T002' AND total_score = 87.4000))) = 2
    AND (SELECT COUNT(*) FROM eval_score_detail d JOIN eval_submission s USING(submission_id)
          WHERE s.task_id = @te_main_task AND s.student_id = 'S019' AND s.offering_id = 'O007') = 6);
CALL sp_te_test_expect_error('Test 6 未选课学生拦截',
    'CALL sp_te_eval_submit(@te_main_task,''S001'',''O007'',JSON_ARRAY(CAST(@te_rating_t1 AS JSON)))',1644,'未有效选修');
CALL sp_te_test_expect_error('Test 6 已退课学生拦截',
    'CALL sp_te_eval_submit(@te_main_task,''S008'',''O016'',JSON_ARRAY(CAST(@te_withdrawn_rating AS JSON)))',1644,'未有效选修');
CALL sp_te_test_expect_error('Test 6 非本班教师拦截',
    'CALL sp_te_eval_submit(@te_main_task,''S020'',''O007'',JSON_ARRAY(CAST(@te_outsider AS JSON)))',1644,'非本班任课教师');
CALL sp_te_test_expect_error('Test 6 重复评分拦截',
    'CALL sp_te_eval_submit(@te_main_task,''S019'',''O007'',JSON_ARRAY(CAST(@te_rating_t1 AS JSON)))',1644,'不可重复评价');
CALL sp_te_test_expect_error('Test 6 分值越界拦截',
    'CALL sp_te_eval_submit(@te_main_task,''S020'',''O007'',JSON_ARRAY(CAST(@te_bad_rating AS JSON)))',1644,'指标分值超出');
CALL sp_te_test_expect_error('Test 6 漏评指标拦截',
    'CALL sp_te_eval_submit(@te_main_task,''S020'',''O007'',JSON_ARRAY(CAST(@te_missing_score AS JSON)))',1644,'每个评教指标');
CALL sp_te_test_expect_error('Test 6 未开始的评教任务拦截',
    'CALL sp_te_eval_submit(@te_future_task,''S020'',''O007'',JSON_ARRAY(CAST(@te_rating_t1 AS JSON)))',1644,'评教开放时段');

-- 使用 2025-2 的独立任务，等待服务器时钟越过截止时间。
SET @te_deadline = SYSDATE(6) + INTERVAL 5 SECOND;
CALL sp_te_eval_create_task('2025-2','评教超时验收任务',SYSDATE(6) - INTERVAL 1 DAY,@te_deadline,@te_short_task);
CALL sp_te_eval_save_indicator(@te_short_task,1,'课堂','组织是否清晰',10,100);
CALL sp_te_eval_publish(@te_short_task,'OFFICE-EVAL');
CALL sp_te_test_expect_error('Test 6 跨学期教学班拦截',
    'CALL sp_te_eval_submit(@te_short_task,''S020'',''O007'',JSON_ARRAY(CAST(@te_rating_t1 AS JSON)))',1644,'教学班与评教任务学期不一致');
DO SLEEP(GREATEST(0, TIMESTAMPDIFF(MICROSECOND, SYSDATE(6), @te_deadline) / 1000000.0) + 0.05);
CALL sp_te_test_assert('Test 6 时间窗结束后状态自动为已结束',
    (SELECT status = '已结束' FROM v_te_eval_task_status WHERE task_id = @te_short_task));
CALL sp_te_test_expect_error('Test 6 超出截止时间拦截',
    'CALL sp_te_eval_submit(@te_short_task,''S001'',''O003'',JSON_ARRAY(JSON_OBJECT(''teacher_id'',''T001'',''scores'',JSON_OBJECT(''1'',9))))',
    1644,'评教开放时段');
SELECT s.task_id, s.student_id, s.offering_id, s.teacher_id, i.item_no, i.prompt, d.score, s.total_score
  FROM eval_submission s JOIN eval_score_detail d USING (submission_id)
  JOIN eval_indicator i USING (indicator_id)
 WHERE s.task_id = @te_main_task AND s.student_id = 'S019' AND s.offering_id = 'O007'
 ORDER BY s.teacher_id, i.item_no;

-- 事务回滚 | S020 对 T001 的完整评分先写入，T002 第一题超分后整批回滚。
SET @te_headers_before = (SELECT COUNT(*) FROM eval_submission WHERE task_id = @te_main_task);
SET @te_details_before = (SELECT COUNT(*) FROM eval_score_detail d JOIN eval_submission s USING(submission_id) WHERE s.task_id = @te_main_task);
CALL sp_te_test_expect_error('回滚：先写合法的 T001，再因 T002 超分终止',
    'CALL sp_te_eval_submit(@te_main_task,''S020'',''O007'',JSON_ARRAY(CAST(@te_rating_t1 AS JSON),CAST(@te_bad_rating AS JSON)))',1644,'指标分值超出');
CALL sp_te_test_assert('回滚：S020 无评教主记录，任务表头和明细总量均保持原值',
    NOT EXISTS(SELECT 1 FROM eval_submission
                WHERE task_id = @te_main_task AND offering_id = 'O007' AND student_id = 'S020')
    AND (SELECT COUNT(*) FROM eval_submission WHERE task_id = @te_main_task) = @te_headers_before
    AND (SELECT COUNT(*) FROM eval_score_detail d JOIN eval_submission s USING(submission_id)
          WHERE s.task_id = @te_main_task) = @te_details_before);
SELECT @te_headers_before AS submissions_before,
       (SELECT COUNT(*) FROM eval_submission WHERE task_id = @te_main_task) AS submissions_after,
       @te_details_before AS details_before,
       (SELECT COUNT(*) FROM eval_score_detail d JOIN eval_submission s USING(submission_id)
         WHERE s.task_id = @te_main_task) AS details_after,
       (SELECT COUNT(*) FROM eval_submission WHERE task_id = @te_main_task AND student_id = 'S020' AND offering_id = 'O007') AS s020_submissions;

-- Test 7 | 教师查看 O007 一门课的逐项得分与匿名建议。
CALL sp_te_test_assert('Test 7 T001 指标均为 9 个样本和 90% 参评率',
    (SELECT COUNT(*) FROM v_te_eval_indicator_result
      WHERE task_id = @te_main_task AND offering_id = 'O007' AND teacher_id = 'T001'
        AND avg_item_score IS NOT NULL AND item_samples = 9 AND eligible_count = 10 AND participation_pct = 90) = 3);
CALL sp_te_test_assert('Test 7 匿名视图字段与建议输出脱敏',
    (SELECT GROUP_CONCAT(column_name ORDER BY ordinal_position)
       FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'v_te_eval_anonymous_comments')
       = 'task_id,term_id,offering_id,course_id,course_name,teacher_id,suggestion'
    AND EXISTS(SELECT 1 FROM v_te_eval_anonymous_comments WHERE task_id = @te_main_task
                AND offering_id = 'O007' AND teacher_id = 'T001'
                AND suggestion = JSON_UNQUOTE(JSON_EXTRACT(@te_rating_t1,'$.suggestion'))));
SELECT * FROM v_te_eval_indicator_result
 WHERE task_id = @te_main_task AND offering_id = 'O007' AND teacher_id = 'T001' ORDER BY item_no;
SELECT course_name, offering_id, suggestion FROM v_te_eval_anonymous_comments
 WHERE task_id = @te_main_task AND offering_id = 'O007' AND teacher_id = 'T001' ORDER BY suggestion;

-- Test 8 | T001 学期全部课程及跨课程汇总，院校排名在筛选教师前计算。
CALL sp_te_test_assert('Test 8 T001 学期样本数与原始评教一致且排名已计算',
    (SELECT sample_count = 13 AND school_teacher_count = 12 AND school_rank >= 1 AND college_rank >= 1
       FROM v_te_eval_teacher_result WHERE term_id = '2026-1' AND teacher_id = 'T001')
    AND (SELECT SUM(sample_count) FROM v_te_eval_course_result WHERE term_id = '2026-1' AND teacher_id = 'T001') = 13
    AND (SELECT COUNT(*) FROM v_te_eval_course_result WHERE term_id = '2026-1' AND teacher_id = 'T001')
        = (SELECT COUNT(DISTINCT o.course_id) FROM course_offering o
            JOIN offering_teacher a USING (offering_id) WHERE o.term_id = '2026-1' AND a.teacher_id = 'T001'));
SELECT course_id, course_name, avg_score, sample_count, eligible_count, participation_pct,
       college_rank, college_course_count, college_rank_pct, school_rank, school_course_count, school_rank_pct
  FROM v_te_eval_course_result WHERE term_id = '2026-1' AND teacher_id = 'T001' ORDER BY course_id;
SELECT teacher_id, teacher_name, avg_score, sample_count, eligible_count, participation_pct,
       college_rank, college_teacher_count, college_rank_pct, school_rank, school_teacher_count, school_rank_pct
  FROM v_te_eval_teacher_result WHERE term_id = '2026-1' AND teacher_id = 'T001';

-- Test 9 | 12 位有样本教师的学期总分升序取 CEIL(12×0.1)=2。
CALL sp_te_test_assert('Test 9 后 10% 为 T017、T016，分母为 12 位参评教师',
    (SELECT GROUP_CONCAT(teacher_id ORDER BY bottom_rank) FROM v_te_eval_bottom_10 WHERE term_id = '2026-1') = 'T017,T016'
    AND (SELECT COUNT(*) FROM v_te_eval_bottom_10 WHERE term_id = '2026-1' AND school_teacher_count = 12
          AND ((teacher_id = 'T017' AND sample_count = 4 AND bottom_rank_pct = 8.33)
               OR (teacher_id = 'T016' AND sample_count = 5 AND bottom_rank_pct = 16.67))) = 2);
SELECT teacher_id, teacher_name, college_name, avg_score, sample_count, participation_pct,
       school_teacher_count, school_rank, school_rank_pct, bottom_rank, bottom_rank_pct
  FROM v_te_eval_bottom_10 WHERE term_id = '2026-1' ORDER BY bottom_rank;

-- 补充生命周期 | 材料前置校验、退回重交、标题快照和两级审批原子切换。
CALL sp_te_test_expect_error('生命周期：无前置材料时禁止提交中期报告',
    'CALL sp_te_thesis_submit_doc(@te_selection,''S009'',''中期报告'',''thesis/test/midterm.pdf'',NULL,NULL,NULL)',
    1644,'前置毕设材料');
CALL sp_te_thesis_submit_doc(@te_selection,'T003','任务书','thesis/test/task.pdf',NULL,NULL,NULL);
CALL sp_te_thesis_review_doc(@te_selection,'T001','任务书',1,'已下达');
CALL sp_te_thesis_submit_doc(@te_selection,'S009','开题报告','thesis/test/proposal.pdf',NULL,NULL,NULL);
CALL sp_te_thesis_review_doc(@te_selection,'T003','开题报告',0,'请补充验收标准');
CALL sp_te_thesis_submit_doc(@te_selection,'S009','开题报告','thesis/test/proposal-v2.pdf',NULL,NULL,NULL);
CALL sp_te_thesis_review_doc(@te_selection,'T001','开题报告',1,'已补齐');
CALL sp_te_thesis_submit_doc(@te_selection,'S009','中期报告','thesis/test/midterm.pdf',NULL,NULL,NULL);
CALL sp_te_thesis_review_doc(@te_selection,'T001','中期报告',1,'阶段目标已完成');
CALL sp_te_thesis_submit_doc(@te_selection,'S009','定稿论文','thesis/test/final.pdf',NULL,'数据质量','data quality');
CALL sp_te_thesis_submit_doc(@te_selection,'S009','查重报告','thesis/test/similarity.pdf',12.5,NULL,NULL);
CALL sp_te_test_expect_error('生命周期：已上传定稿但查重待审核时禁止录成绩',
    'CALL sp_te_thesis_grade(@te_selection,''T001'',93,''验收'')',1644,'须上传定稿论文并通过查重');
CALL sp_te_thesis_review_doc(@te_selection,'T001','查重报告',1,'已通过查重复核');
CALL sp_te_thesis_review_doc(@te_selection,'T001','定稿论文',1,'内容与格式符合要求');

CALL sp_te_thesis_request_title(@te_selection,'S009','微调','校园教学数据质量巡检平台',
    'Campus Teaching Data Quality Monitoring','聚焦教学数据',@te_title_change);
CALL sp_te_test_expect_error('生命周期：导师初审前禁止题目终审',
    'CALL sp_te_thesis_review_title(@te_title_change,''教务'',''OFFICE-THESIS'',1,''越级'')',1644,'审批节点');
CALL sp_te_thesis_review_title(@te_title_change,'导师','T001',1,'通过初审');
CALL sp_te_test_assert('生命周期：导师初审通过后课题标题保持原值',
    (SELECT title_zh = '校园数据质量巡检平台' FROM thesis_topic WHERE topic_id = @te_topic));
CALL sp_te_thesis_review_title(@te_title_change,'教务','OFFICE-THESIS',1,'通过终审');
CALL sp_te_test_assert('生命周期：终审后新标题已生效，双语旧标题快照仍存在',
    (SELECT title_zh = '校园教学数据质量巡检平台' AND title_en = 'Campus Teaching Data Quality Monitoring'
       FROM thesis_topic WHERE topic_id = @te_topic)
    AND (SELECT office_status = '已通过' AND old_title_zh = '校园数据质量巡检平台'
                AND old_title_en = 'Campus Data Quality Monitoring'
           FROM thesis_title_change WHERE change_id = @te_title_change));

CALL sp_te_thesis_request_advisor(@te_selection,'S009',@te_other_topic,'研究主题转向发布可靠性',@te_advisor_change);
CALL sp_te_thesis_review_advisor(@te_advisor_change,'原导师','T001',1,'同意转出');
CALL sp_te_test_expect_error('生命周期：新课题尚未经新导师审核时禁止终审',
    'CALL sp_te_thesis_review_advisor(@te_advisor_change,''教务'',''OFFICE-THESIS'',1,''越级'')',1644,'审批节点');
CALL sp_te_thesis_review_advisor(@te_advisor_change,'新导师','T002',1,'同意接收');
CALL sp_te_thesis_review_advisor(@te_advisor_change,'教务','OFFICE-THESIS',1,'通过终审');
SET @te_new_selection = (SELECT new_selection_id FROM thesis_advisor_change WHERE change_id = @te_advisor_change);
CALL sp_te_test_assert('生命周期：导师变更更新唯一指导关系，释放旧名额并保留旧材料',
    (SELECT status = '已失效' FROM thesis_selection WHERE selection_id = @te_selection)
    AND (SELECT status = '已选中' AND topic_id = @te_other_topic AND final_paper_uploaded = 0
           FROM thesis_selection WHERE selection_id = @te_new_selection)
    AND (SELECT status = '已发布' FROM thesis_topic WHERE topic_id = @te_topic)
    AND (SELECT status = '已满员' FROM thesis_topic WHERE topic_id = @te_other_topic)
    AND (SELECT COUNT(*) FROM thesis_process_doc WHERE selection_id = @te_selection AND review_status = '已通过') = 5
    AND (SELECT COUNT(*) FROM thesis_process_doc WHERE selection_id = @te_new_selection AND submission_status = '未提交') = 5);
SELECT change_id, old_selection_id, new_selection_id, old_teacher_id, new_teacher_id,
       advisor_status, new_topic_status, office_status
  FROM thesis_advisor_change WHERE change_id = @te_advisor_change;

DROP PROCEDURE sp_te_test_expect_error;
DROP PROCEDURE sp_te_test_assert;
