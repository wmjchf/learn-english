-- 拍照识物历史记录
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS `vision_records` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` BIGINT UNSIGNED NOT NULL,
  `image_relpath` VARCHAR(512) NOT NULL,
  `mime_type` VARCHAR(64) NOT NULL DEFAULT 'image/jpeg',
  `scene` VARCHAR(120) NOT NULL DEFAULT '',
  `objects_json` JSON NOT NULL,
  `scene_english_json` JSON NULL,
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  KEY `idx_vision_records_user_created` (`user_id`, `created_at`),
  CONSTRAINT `fk_vision_records_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
