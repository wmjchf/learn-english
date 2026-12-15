-- 拍照识物日额度（默认 3 次/日）
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS `vision_quota` (
  `user_id` BIGINT UNSIGNED NOT NULL,
  `local_date` DATE NOT NULL,
  `used` INT UNSIGNED NOT NULL DEFAULT 0,
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`user_id`, `local_date`),
  CONSTRAINT `fk_vision_quota_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
