const { pool } = require('../db');
const config = require('../config');
const profileService = require('./profileService');
const { todayLocalDate } = require('./generateQuotaService');

const EXHAUSTED_HINT = '今日用量已耗尽，明日自动刷新，请明天再来';

async function getQuota(userId) {
  const profile = await profileService.ensureProfile(userId);
  const localDate = todayLocalDate(profile.timezone);
  const dailyLimit = Math.max(1, config.vision.dailyQuota || 3);

  const [rows] = await pool.query(
    `SELECT used FROM vision_quota
     WHERE user_id = :userId AND local_date = :localDate
     LIMIT 1`,
    { userId, localDate },
  );
  const used = rows[0]?.used || 0;
  const remaining = Math.max(0, dailyLimit - used);
  return {
    localDate,
    dailyLimit,
    used,
    remaining,
    canUse: remaining > 0,
    hint: remaining > 0 ? '' : EXHAUSTED_HINT,
  };
}

async function consume(userId) {
  const quota = await getQuota(userId);
  if (!quota.canUse) {
    const err = new Error(EXHAUSTED_HINT);
    err.status = 402;
    err.code = 'VISION_QUOTA_EXCEEDED';
    throw err;
  }
  await pool.query(
    `INSERT INTO vision_quota (user_id, local_date, used)
     VALUES (:userId, :localDate, 1)
     ON DUPLICATE KEY UPDATE used = used + 1`,
    { userId, localDate: quota.localDate },
  );
  return getQuota(userId);
}

async function refund(userId, localDate) {
  await pool.query(
    `UPDATE vision_quota
     SET used = GREATEST(used - 1, 0)
     WHERE user_id = :userId AND local_date = :localDate`,
    { userId, localDate },
  );
}

module.exports = { getQuota, consume, refund, EXHAUSTED_HINT };
