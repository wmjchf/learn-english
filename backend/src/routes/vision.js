const express = require('express');
const { requireAuth } = require('../middleware/auth');
const visionLabelService = require('../services/visionLabelService');
const visionSceneService = require('../services/visionSceneService');
const visionQuotaService = require('../services/visionQuotaService');
const visionRecordService = require('../services/visionRecordService');
const analyticsService = require('../services/analyticsService');

const router = express.Router();

router.use(requireAuth);

/** 识物日额度（前端可不展示次数，仅用于拦截） */
router.get('/quota', async (req, res, next) => {
  try {
    const quota = await visionQuotaService.getQuota(req.auth.userId);
    res.json({
      canUse: quota.canUse,
      remaining: quota.remaining,
      hint: quota.hint,
    });
  } catch (err) {
    next(err);
  }
});

/** 识物历史列表 */
router.get('/records', async (req, res, next) => {
  try {
    const items = await visionRecordService.listByUser(req.auth.userId);
    res.json({ items });
  } catch (err) {
    next(err);
  }
});

/** 识物历史详情 */
router.get('/records/:id', async (req, res, next) => {
  try {
    const item = await visionRecordService.getById(
      req.auth.userId,
      req.params.id,
    );
    res.json({ item });
  } catch (err) {
    next(err);
  }
});

/** 识物历史原图（需登录） */
router.get('/records/:id/image', async (req, res, next) => {
  try {
    const file = await visionRecordService.getImageFile(
      req.auth.userId,
      req.params.id,
    );
    res.setHeader('Content-Type', file.mimeType);
    res.setHeader('Cache-Control', 'private, max-age=86400');
    res.sendFile(file.absPath);
  } catch (err) {
    next(err);
  }
});

/** 补写场景英语到已有记录 */
router.patch('/records/:id', async (req, res, next) => {
  try {
    const sceneEnglish =
      req.body?.sceneEnglish || req.body?.scene_english || req.body;
    const item = await visionRecordService.updateSceneEnglish(
      req.auth.userId,
      req.params.id,
      {
        place: sceneEnglish?.place,
        placeZh: sceneEnglish?.placeZh || sceneEnglish?.place_zh,
        paragraphEn:
          sceneEnglish?.paragraphEn || sceneEnglish?.paragraph_en,
        paragraphZh:
          sceneEnglish?.paragraphZh || sceneEnglish?.paragraph_zh,
        lines: sceneEnglish?.lines,
      },
    );
    res.json({ item });
  } catch (err) {
    next(err);
  }
});

/** 拍照识物：图中物体 → 英文 + 中文（扣日额度，并写入历史） */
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

    let recordId = null;
    if (Array.isArray(data.objects) && data.objects.length > 0) {
      try {
        const saved = await visionRecordService.createFromLabel({
          userId: req.auth.userId,
          imageBase64,
          mimeType,
          objects: data.objects,
          scene: data.scene,
        });
        recordId = saved.id;
      } catch (saveErr) {
        console.error('[vision] save record failed', saveErr);
      }
    }

    // 识物埋点：有结果才记（空识别不计入）
    if (Array.isArray(data.objects) && data.objects.length > 0) {
      try {
        await analyticsService.trackVisionLabel(req.auth.userId, {
          objectCount: data.objects.length,
          recordId,
        });
      } catch (trackErr) {
        console.error('[vision] analytics failed', trackErr);
      }
    }

    res.json({ ...data, recordId });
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
    const recordId = req.body?.recordId || req.body?.record_id;
    if (recordId) {
      try {
        await visionRecordService.updateSceneEnglish(
          req.auth.userId,
          recordId,
          data,
        );
      } catch (saveErr) {
        console.error('[vision] update scene english failed', saveErr);
      }
    }
    res.json(data);
  } catch (err) {
    next(err);
  }
});

module.exports = router;
