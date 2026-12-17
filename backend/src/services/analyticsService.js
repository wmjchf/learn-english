const { pool } = require('../db');
const profileService = require('./profileService');
const { todayLocalDate } = require('./generateQuotaService');

const EVENT_APP_OPEN = 'app_open';
const EVENT_VISION_LABEL = 'vision_label';

function monthStart(localDate) {
  return `${String(localDate).slice(0, 8)}01`;
}

function dayStart(localDate) {
  return `${localDate} 00:00:00`;
}

async function resolveLocalDate(userId) {
  const profile = await profileService.ensureProfile(userId);
  return todayLocalDate(profile.timezone || 'Asia/Shanghai');
}

/** 记一次日活（同用户同日只记一条）。 */
async function pingActive(userId) {
  const localDate = await resolveLocalDate(userId);
  const [result] = await pool.query(
    `INSERT IGNORE INTO analytics_daily_active (user_id, local_date)
     VALUES (:userId, :localDate)`,
    { userId, localDate },
  );
  // 仅「当日首次」写 app_open，避免前台反复切回刷事件
  if (result.affectedRows > 0) {
    await trackEvent(userId, EVENT_APP_OPEN, { localDate });
  }
  return { localDate, ok: true, firstToday: result.affectedRows > 0 };
}

async function trackEvent(userId, eventName, props = null) {
  const name = String(eventName || '')
    .trim()
    .slice(0, 64);
  if (!name) {
    const err = new Error('缺少事件名');
    err.status = 400;
    err.code = 'EVENT_REQUIRED';
    throw err;
  }
  if (props == null) {
    await pool.query(
      `INSERT INTO analytics_events (user_id, event_name)
       VALUES (:userId, :eventName)`,
      { userId, eventName: name },
    );
  } else {
    await pool.query(
      `INSERT INTO analytics_events (user_id, event_name, props_json)
       VALUES (:userId, :eventName, CAST(:props AS JSON))`,
      { userId, eventName: name, props: JSON.stringify(props) },
    );
  }
  return { ok: true };
}

async function trackVisionLabel(userId, props = null) {
  return trackEvent(userId, EVENT_VISION_LABEL, props);
}

async function countActive(fromDate, toDate) {
  const [rows] = await pool.query(
    `SELECT COUNT(DISTINCT user_id) AS c
     FROM analytics_daily_active
     WHERE local_date >= :fromDate AND local_date <= :toDate`,
    { fromDate, toDate },
  );
  return Number(rows[0]?.c || 0);
}

/**
 * 汇总：日活 / 月活 / 识物次数（今日、本月、累计）。
 * 日历日按 Asia/Shanghai。
 */
async function getSummary() {
  const tz = 'Asia/Shanghai';
  const today = todayLocalDate(tz);
  const monthBegin = monthStart(today);

  const dau = await countActive(today, today);
  const mau = await countActive(monthBegin, today);

  const [visionTodayRows] = await pool.query(
    `SELECT COUNT(*) AS c FROM analytics_events
     WHERE event_name = :eventName
       AND created_at >= :fromAt
       AND created_at < DATE_ADD(:fromAt, INTERVAL 1 DAY)`,
    { eventName: EVENT_VISION_LABEL, fromAt: dayStart(today) },
  );
  const [visionMonthRows] = await pool.query(
    `SELECT COUNT(*) AS c FROM analytics_events
     WHERE event_name = :eventName
       AND created_at >= :fromAt
       AND created_at < DATE_ADD(:todayStart, INTERVAL 1 DAY)`,
    {
      eventName: EVENT_VISION_LABEL,
      fromAt: dayStart(monthBegin),
      todayStart: dayStart(today),
    },
  );
  const [visionTotalRows] = await pool.query(
    `SELECT COUNT(*) AS c FROM analytics_events WHERE event_name = :eventName`,
    { eventName: EVENT_VISION_LABEL },
  );

  return {
    timezone: tz,
    localDate: today,
    monthStart: monthBegin,
    dau,
    mau,
    vision: {
      today: Number(visionTodayRows[0]?.c || 0),
      month: Number(visionMonthRows[0]?.c || 0),
      total: Number(visionTotalRows[0]?.c || 0),
    },
  };
}

module.exports = {
  pingActive,
  trackEvent,
  trackVisionLabel,
  getSummary,
  EVENT_APP_OPEN,
  EVENT_VISION_LABEL,
};
