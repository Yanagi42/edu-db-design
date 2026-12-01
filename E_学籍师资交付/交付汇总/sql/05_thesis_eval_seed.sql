-- 成员 D | 在 01_base、02_course 与本模块 DDL 之后执行一次。
USE edu_system;
SET NAMES utf8mb4 COLLATE utf8mb4_0900_ai_ci;

CREATE TEMPORARY TABLE thesis_seed_topic (
    seq TINYINT UNSIGNED PRIMARY KEY,
    teacher_id VARCHAR(16) NOT NULL,
    college_id VARCHAR(16) NOT NULL,
    major_id VARCHAR(16) NOT NULL,
    title_zh VARCHAR(200) NOT NULL,
    title_en VARCHAR(250) NOT NULL,
    focus_area VARCHAR(100) NOT NULL,
    description VARCHAR(1000) NOT NULL,
    review_ok BOOLEAN NOT NULL
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO thesis_seed_topic VALUES
(1,'T001','COL01','MAJ01','面向校园的图书流通分析平台','Campus Library Circulation Analytics','数据分析','构建图书周转、借阅画像与缺藏预警报表。',1),
(2,'T002','COL01','MAJ01','实验室预约与设备台账系统','Laboratory Booking and Equipment Registry','信息系统','实现设备预约、维护追踪和冲突处理。',1),
(3,'T003','COL01','MAJ01','低延迟日志检索服务','Low-Latency Log Retrieval Service','信息检索','实现日志索引并验证检索延迟与吞吐。',1),
(4,'T004','COL01','MAJ01','校园离线地图与无障碍导航','Offline Campus Map and Accessible Routing','空间计算','构建离线路径规划和无障碍路线推荐。',1),
(5,'T005','COL01','MAJ02','课程小组协作看板','Course Team Collaboration Board','软件工程','设计任务看板、版本追踪和进度统计。',1),
(6,'T006','COL01','MAJ02','基于规则的实验报告查验工具','Rule-Based Lab Report Validation','自动化测试','实现报告字段查验和规则配置。',1),
(7,'T007','COL01','MAJ02','实习岗位信息与申请管理系统','Internship Listing and Application Management','软件架构','实现岗位发布、申请流转与数据统计。',1),
(8,'T002','COL01','MAJ02','教学资源版本发布平台','Teaching Resource Version Publishing','持续交付','设计资源版本管理、发布和回退流程。',1),
(9,'T008','COL02','MAJ03','移动网络覆盖质量可视化','Mobile Network Coverage Visualization','网络测量','建立采样分析与栅格覆盖质量展示。',1),
(10,'T009','COL02','MAJ03','物联网终端功耗评估系统','IoT Device Power Evaluation System','物联网','采集低功耗终端实验数据并评估工作周期。',1),
(11,'T010','COL02','MAJ03','无线信道仿真与盲区评估','Wireless Channel Simulation and Blind Spot Analysis','无线通信','比较校园场景下不同传播模型的盲区分布。',1),
(12,'T011','COL02','MAJ03','边缘网关状态监测平台','Edge Gateway Monitoring Platform','边缘计算','建立网关状态采集、异常告警和日常巡检服务。',1),
(13,'T003','COL01','MAJ01','面向课程资料的检索质量评估','Search Quality Evaluation for Course Materials','检索评估','构建标注数据集并比较常见检索策略。',1),
(14,'T005','COL01','MAJ02','软件缺陷数据整合方案','Software Defect Data Integration Proposal','质量管理','整理不同项目的缺陷数据和指标定义。',0);

CREATE TEMPORARY TABLE thesis_seed_student (
    student_id VARCHAR(16) PRIMARY KEY,
    topic_seq TINYINT UNSIGNED NOT NULL,
    final_score DECIMAL(5,2) NULL
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO thesis_seed_student VALUES
('S001',1,96),('S002',1,84),('S003',2,93.50),('S004',2,NULL),
('S005',3,90),('S006',3,NULL),('S007',4,78),('S008',4,NULL),
('S021',5,92),('S022',5,NULL),('S023',6,88.50),('S024',6,NULL),
('S025',7,89.99),('S026',7,NULL),('S027',8,NULL),('S028',8,NULL),
('S041',9,95),('S042',9,NULL),('S043',10,81),('S044',10,NULL),
('S045',11,NULL),('S046',11,NULL);

DELIMITER $$
CREATE PROCEDURE sp_te_seed_thesis()
BEGIN
    DECLARE v_seq, v_review_ok TINYINT UNSIGNED;
    DECLARE v_teacher, v_college, v_major, v_student VARCHAR(16);
    DECLARE v_zh VARCHAR(200);
    DECLARE v_en VARCHAR(250);
    DECLARE v_focus VARCHAR(100);
    DECLARE v_description VARCHAR(1000);
    DECLARE v_topic, v_selection BIGINT UNSIGNED;
    DECLARE v_score DECIMAL(5,2);
    DECLARE v_path VARCHAR(300);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE topics CURSOR FOR
        SELECT seq, teacher_id, college_id, major_id, title_zh, title_en, focus_area, description, review_ok
          FROM thesis_seed_topic ORDER BY seq;
    DECLARE students CURSOR FOR
        SELECT s.student_id, x.topic_id, t.teacher_id, t.focus_area, s.final_score
          FROM thesis_seed_student s JOIN thesis_seed_topic t ON t.seq = s.topic_seq
          JOIN thesis_topic x ON x.graduation_year = 2027 AND x.title_zh = t.title_zh
         ORDER BY s.student_id;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    OPEN topics;
    topic_loop: LOOP
        FETCH topics INTO v_seq, v_teacher, v_college, v_major, v_zh, v_en, v_focus, v_description, v_review_ok;
        IF v_done THEN LEAVE topic_loop; END IF;
        CALL sp_te_thesis_create_topic(
            2027, v_zh, v_en, v_description, '教师科研', '导师拟题', '工学', '设计', '应用研究',
            '中文', 1, v_focus, v_teacher, NULL, NULL, NULL, v_college, 2, 3,
            '本科毕设工作组', JSON_ARRAY(v_major), v_topic
        );
        CALL sp_te_thesis_review_topic(v_topic, 'OFFICE-THESIS', v_review_ok);
    END LOOP;
    CLOSE topics;

    SET v_done = FALSE;
    OPEN students;
    student_loop: LOOP
        FETCH students INTO v_student, v_topic, v_teacher, v_focus, v_score;
        IF v_done THEN LEAVE student_loop; END IF;
        CALL sp_te_thesis_apply(v_student, 2027, v_topic, v_selection);
        CALL sp_te_thesis_decide(v_selection, v_teacher, 1);
        SET v_path = CONCAT('thesis/2027/',v_student,'/');
        CALL sp_te_thesis_submit_doc(v_selection, v_teacher, '任务书', CONCAT(v_path,'task.pdf'), NULL, NULL, NULL);
        CALL sp_te_thesis_review_doc(v_selection, v_teacher, '任务书', 1, '明确设计内容与验收标准');
        IF v_score IS NOT NULL THEN
            CALL sp_te_thesis_submit_doc(v_selection, v_student, '开题报告', CONCAT(v_path,'proposal.pdf'), NULL, NULL, NULL);
            CALL sp_te_thesis_review_doc(v_selection, v_teacher, '开题报告', 1, '已明确技术路线');
            CALL sp_te_thesis_submit_doc(v_selection, v_student, '中期报告', CONCAT(v_path,'midterm.pdf'), NULL, NULL, NULL);
            CALL sp_te_thesis_review_doc(v_selection, v_teacher, '中期报告', 1, '原型和阶段测试已完成');
            CALL sp_te_thesis_submit_doc(v_selection, v_student, '查重报告', CONCAT(v_path,'similarity.pdf'), 8 + MOD(v_score,7), NULL, NULL);
            CALL sp_te_thesis_review_doc(v_selection, v_teacher, '查重报告', 1, '查重复核通过');
            CALL sp_te_thesis_submit_doc(v_selection, v_student, '定稿论文', CONCAT(v_path,'final.pdf'), NULL,
                                        CONCAT(v_focus,'；系统设计'), 'system design; applied computing');
            CALL sp_te_thesis_review_doc(v_selection, v_teacher, '定稿论文', 1, '定稿格式与内容通过');
            CALL sp_te_thesis_grade(v_selection, v_teacher, v_score,
                                   IF(v_score >= 90,'系统完整，实验与论证充分','完成预定任务，仍有优化空间'));
        END IF;
    END LOOP;
    CLOSE students;
END$$
DELIMITER ;

CALL sp_te_seed_thesis();
DROP PROCEDURE sp_te_seed_thesis;
DROP TEMPORARY TABLE thesis_seed_student;
DROP TEMPORARY TABLE thesis_seed_topic;

-- 使用执行时钟生成开放窗口，长期保留 2026-1 这个公共学期作为统计维度。
SET @te_seed_time = NOW(6);
CALL sp_te_eval_create_task('2026-1','2026-1 学生评教', @te_seed_time - INTERVAL 1 DAY,
                            @te_seed_time + INTERVAL 30 DAY, @te_seed_task);
CALL sp_te_eval_save_indicator(@te_seed_task,1,'教学组织','目标明确，重点安排合理',10,30);
CALL sp_te_eval_save_indicator(@te_seed_task,2,'教学效果','讲解清晰，能用实例解释知识',20,45);
CALL sp_te_eval_save_indicator(@te_seed_task,3,'学习支持','反馈及时，能帮助纠正理解偏差',5,25);
CALL sp_te_eval_publish(@te_seed_task,'OFFICE-EVAL');

CREATE TEMPORARY TABLE eval_seed_assignment (
    offering_id VARCHAR(16) NOT NULL,
    teacher_id VARCHAR(16) NOT NULL,
    first_student SMALLINT UNSIGNED NOT NULL,
    last_student SMALLINT UNSIGNED NOT NULL,
    score_level TINYINT UNSIGNED NOT NULL,
    suggestion VARCHAR(1000) NOT NULL,
    PRIMARY KEY(offering_id,teacher_id)
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO eval_seed_assignment VALUES
('O007','T001',11,18,94,'建议提供更多索引执行计划的对照示例。'),
('O007','T002',11,18,88,'实验前可以补充事务隔离级别的预习材料。'),
('O008','T003',11,15,91,'希望在课后公布典型题的解题思路。'),
('O009','T004',31,35,86,'抓包实验有帮助，建议增加分组讨论。'),
('O009','T005',31,36,79,'建议在子网划分的练习中增加一个完整示范。'),
('O010','T001',1,4,96,'保留阶段评审并提供同伴反馈模板。'),
('O011','T002',1,3,89,'希望把习题与往年综合实验结合起来。'),
('O013','T008',41,44,84,'建议提前发放移动通信实验配置说明。'),
('O013','T009',41,43,80,'无线信道案例清晰，可以多留一些提问时间。'),
('O014','T012',61,66,92,'希望补充模型评估结果的解释方法。'),
('O014','T013',61,64,82,'建议同步提供演示代码和可复现数据。'),
('O015','T016',71,75,73,'希望增加案例练习，并明确项目检查节点。'),
('O016','T017',11,14,69,'建议把课程项目拆成若干次课内指导。'),
('O017','T007',11,13,87,'可以增加项目代码互查的环节。'),
('O018','T005',31,33,78,'建议提供一份基础环境的排错说明。');

DELIMITER $$
CREATE PROCEDURE sp_te_seed_eval(IN p_task BIGINT UNSIGNED)
BEGIN
    DECLARE v_offering, v_teacher, v_student VARCHAR(16);
    DECLARE v_first, v_last, v_student_no SMALLINT UNSIGNED;
    DECLARE v_level, v_variant INT;
    DECLARE v_suggestion VARCHAR(1000);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE assignments CURSOR FOR
        SELECT offering_id, teacher_id, first_student, last_student, score_level, suggestion
          FROM eval_seed_assignment ORDER BY offering_id, teacher_id;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    OPEN assignments;
    assignment_loop: LOOP
        FETCH assignments INTO v_offering, v_teacher, v_first, v_last, v_level, v_suggestion;
        IF v_done THEN LEAVE assignment_loop; END IF;
        SET v_student_no = v_first;
        WHILE v_student_no <= v_last DO
            SET v_student = CONCAT('S', LPAD(v_student_no,3,'0'));
            SET v_variant = v_level + MOD(v_student_no, 3) - 1;
            CALL sp_te_eval_submit(
                p_task, v_student, v_offering,
                JSON_ARRAY(JSON_OBJECT(
                    'teacher_id',v_teacher,
                    'scores',JSON_OBJECT('1',(v_variant + 2)*0.1,'2',(v_variant - 2)*0.2,'3',(v_variant + 1)*0.05),
                    'suggestion',IF(v_student_no = v_first, v_suggestion, NULL)
                ))
            );
            SET v_student_no = v_student_no + 1;
        END WHILE;
    END LOOP;
    CLOSE assignments;
END$$
DELIMITER ;

CALL sp_te_seed_eval(@te_seed_task);
DROP PROCEDURE sp_te_seed_eval;
DROP TEMPORARY TABLE eval_seed_assignment;
