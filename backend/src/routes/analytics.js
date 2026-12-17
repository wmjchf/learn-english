const express = require('express');
const { requireAuth } = require('../middleware/auth');
const config = require('../config');
const analyticsService = require('../services/analyticsService');

const router = express.Router();

function requireAdminToken(req, res, next) {
  const expected = String(config.admin?.token || '').trim();
  if (!expected) {
    return res.status(503).json({
      message: '未配置 ADMIN_TOKEN',
      code: 'ADMIN_TOKEN_MISSING',
    });
  }
  const got = String(
    req.headers['x-admin-token'] ||
      req.query.token ||
      req.body?.token ||
      '',
  ).trim();
  if (!got || got !== expected) {
    return res.status(401).json({ message: '口令无效', code: 'UNAUTHORIZED' });
  }
  return next();
}

/** 官网后台：日活 / 月活 / 识物汇总（ADMIN_TOKEN） */
router.get('/summary', requireAdminToken, async (req, res, next) => {
  try {
    const summary = await analyticsService.getSummary();
    res.json({ summary });
  } catch (err) {
    next(err);
  }
});

/** 以下需登录：App 埋点上报 */
router.post('/ping', requireAuth, async (req, res, next) => {
  try {
    const data = await analyticsService.pingActive(req.auth.userId);
    res.json(data);
  } catch (err) {
    next(err);
  }
});

router.post('/event', requireAuth, async (req, res, next) => {
  try {
    const name = req.body?.name || req.body?.event || req.body?.eventName;
    const props = req.body?.props ?? req.body?.props_json ?? null;
    const data = await analyticsService.trackEvent(
      req.auth.userId,
      name,
      props,
    );
    res.json(data);
  } catch (err) {
    next(err);
  }
});

module.exports = router;
