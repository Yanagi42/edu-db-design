-- E 造数：只复用 A 已存在人员；申请保留待审核，不提前修改其公共主数据。
SET NAMES utf8mb4;
USE edu_system;
DELIMITER $$
DROP PROCEDURE IF EXISTS sp_es_seed$$
CREATE PROCEDURE sp_es_seed()
BEGIN
  IF NOT EXISTS(SELECT 1 FROM es_status_request WHERE request_id='ESS001') THEN
    CALL sp_es_apply_status('ESS001','S078','复学',NULL,'S078','休学原因已消除，申请复学');
  END IF;
  IF NOT EXISTS(SELECT 1 FROM es_status_request WHERE request_id='ESS002') THEN
    CALL sp_es_apply_status('ESS002','S001','毕业',NULL,'S001','提交毕业资格审核');
  END IF;
  IF NOT EXISTS(SELECT 1 FROM es_teacher_request WHERE request_id='EST001') THEN
    CALL sp_es_apply_teacher('EST001','T018','副教授','在职','T018','职称评审材料已提交');
  END IF;
END$$
CALL sp_es_seed()$$
DROP PROCEDURE sp_es_seed$$
DELIMITER ;
SELECT 'E_SEED' AS stage,(SELECT COUNT(*) FROM es_status_request) AS student_requests,
  (SELECT COUNT(*) FROM es_teacher_request) AS teacher_requests;
