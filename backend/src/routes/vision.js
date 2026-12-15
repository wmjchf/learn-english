const express = require('express');
const { requireAuth } = require('../middleware/auth');
const visionLabelService = require('../services/visionLabelService');
const visionSceneService = require('../services/visionSceneService');
const visionQuotaService = require('../services/visionQuotaService');

const router = express.Router();

router.use(requireAuth);

/** 识物日额度（前端可不展示次数，仅用于拦截） */
router.get('/quota', async (req, res, next) => {
  try {
    const quota = await visionQuotaService.getQuota(req.auth.userId);
    res.json({
      canUse: quota.canUse,
      // 不主动暴露剩余次数字段给客户端展示；仍返回便于调试
      remaining: quota.remaining,
      hint: quota.hint,
    });
  } catch (err) {
    next(err);
  }
});

/** 拍照识物：图中物体 → 英文 + 中文（扣日额度） */
router.post('/label', async (req, res, next) => {
  let localDate = null;
  try {
    const quotaAfter = await visionQuotaService.consume(req.auth.userId);
    localDate = quotaAfter.localDate;

    const imageBase64 =
      req.body?.imageBase64 ||
      req.body?.image_base64 ||
      req.body?.image ||
      '';
    const mimeType = req.body?.mimeType || req.body?.mime_type;
    const data = await visionLabelService.labelObjects({
      imageBase64,
      mimeType,
    });
    res.json(data);
  } catch (err) {
    if (localDate && err?.code !== 'VISION_QUOTA_EXCEEDED') {
      try {
        await visionQuotaService.refund(req.auth.userId, localDate);
      } catch (_) {
        /* ignore refund failure */
      }
    }
    next(err);
  }
});

/** 识物后：按场景生成地道英语小段 + 实用句（不另扣额度） */
router.post('/scene-english', async (req, res, next) => {
  try {
    const data = await visionSceneService.generateSceneEnglish({
      scene: req.body?.scene,
      objects: req.body?.objects,
    });
    res.json(data);
  } catch (err) {
    next(err);
  }
});

module.exports = router;
