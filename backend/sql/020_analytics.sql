-- 埋点：日活去重 + 事件流水（识物等）
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS `analytics_daily_active` (
  `user_id` BIGINT UNSIGNED NOT NULL,
  `local_date` DATE NOT NULL,
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`user_id`, `local_date`),
  KEY `idx_ada_date` (`local_date`),
  CONSTRAINT `fk_ada_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `analytics_events` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` BIGINT UNSIGNED NOT NULL,
  `event_name` VARCHAR(64) NOT NULL,
  `props_json` JSON NULL,
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  KEY `idx_ae_event_created` (`event_name`, `created_at`),
  KEY `idx_ae_user_event` (`user_id`, `event_name`, `created_at`),
  CONSTRAINT `fk_ae_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
