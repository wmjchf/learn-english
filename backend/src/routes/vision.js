const express = require('express');
const { requireAuth } = require('../middleware/auth');
const visionLabelService = require('../services/visionLabelService');
const visionSceneService = require('../services/visionSceneService');

const router = express.Router();

router.use(requireAuth);

/** 拍照识物：图中物体 → 英文 + 中文 */
router.post('/label', async (req, res, next) => {
  try {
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
    next(err);
  }
});

/** 识物后：按场景生成地道英语小段 + 实用句 */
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
