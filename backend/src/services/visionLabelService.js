const config = require('../config');
const { chatCompletion, parseJsonContent } = require('./llmClient');

const MAX_OBJECTS = 8;
const MAX_IMAGE_CHARS = 6_000_000; // ~4.5MB base64

function normalizeMime(raw) {
  const s = String(raw || '')
    .trim()
    .toLowerCase();
  if (s === 'image/jpg' || s === 'jpg' || s === 'jpeg') return 'image/jpeg';
  if (s === 'image/png' || s === 'png') return 'image/png';
  if (s === 'image/webp' || s === 'webp') return 'image/webp';
  if (s.startsWith('image/')) return s;
  return 'image/jpeg';
}

function stripDataUrl(input) {
  const s = String(input || '').trim();
  const m = s.match(/^data:([^;]+);base64,(.+)$/i);
  if (m) {
    return { mime: normalizeMime(m[1]), base64: m[2].replace(/\s/g, '') };
  }
  return { mime: null, base64: s.replace(/\s/g, '') };
}

function cleanLemma(raw) {
  return String(raw || '')
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9\s\-']/g, '')
    .replace(/\s+/g, ' ')
    .slice(0, 64);
}

function clamp01(n) {
  if (!Number.isFinite(n)) return 0;
  return Math.min(1, Math.max(0, n));
}

/**
 * Qwen3-VL 原生空间是 0–1000 的 bbox_2d；也兼容 0–1 / xywh。
 * 统一成相对整图 0–1 的 {x1,y1,x2,y2}。
 */
function normalizeBBox(raw) {
  let nums = null;
  if (Array.isArray(raw) && raw.length >= 4) {
    nums = raw.slice(0, 4).map((v) => Number(v));
  } else if (raw && typeof raw === 'object') {
    if (raw.x1 != null && raw.y1 != null && raw.x2 != null && raw.y2 != null) {
      nums = [Number(raw.x1), Number(raw.y1), Number(raw.x2), Number(raw.y2)];
    } else if (
      raw.x != null &&
      raw.y != null &&
      (raw.w != null || raw.width != null) &&
      (raw.h != null || raw.height != null)
    ) {
      const x = Number(raw.x);
      const y = Number(raw.y);
      const w = Number(raw.w ?? raw.width);
      const h = Number(raw.h ?? raw.height);
      nums = [x, y, x + w, y + h];
    }
  }
  if (!nums || nums.some((n) => !Number.isFinite(n))) return null;

  let [a, b, c, d] = nums;
  const maxAbs = Math.max(Math.abs(a), Math.abs(b), Math.abs(c), Math.abs(d));

  // Qwen3-VL 训练格式：0–1000 整数框
  if (maxAbs > 1.5) {
    a /= 1000;
    b /= 1000;
    c /= 1000;
    d /= 1000;
  }

  let x1 = clamp01(Math.min(a, c));
  let y1 = clamp01(Math.min(b, d));
  let x2 = clamp01(Math.max(a, c));
  let y2 = clamp01(Math.max(b, d));

  // 过小框略放大，避免点不到
  if (x2 - x1 < 0.03) {
    const mid = (x1 + x2) / 2;
    x1 = clamp01(mid - 0.04);
    x2 = clamp01(mid + 0.04);
  }
  if (y2 - y1 < 0.03) {
    const mid = (y1 + y2) / 2;
    y1 = clamp01(mid - 0.04);
    y2 = clamp01(mid + 0.04);
  }

  // 几乎铺满整图的框通常是胡说，丢掉
  if (x2 - x1 > 0.92 && y2 - y1 > 0.92) return null;

  return { x1, y1, x2, y2 };
}

function pickRawBBox(item) {
  return (
    item?.bbox_2d ||
    item?.bbox2d ||
    item?.bbox ||
    item?.box ||
    item?.bounding_box ||
    item?.boundingBox ||
    null
  );
}

/**
 * 识别图中可见物体，返回英文词 + 中文翻译 + 相对框。
 * @param {{ imageBase64: string, mimeType?: string }} input
 */
async function labelObjects({ imageBase64, mimeType } = {}) {
  if (!config.llm.apiKey) {
    const err = new Error('未配置 LLM');
    err.status = 500;
    err.code = 'LLM_NOT_CONFIGURED';
    throw err;
  }

  const parsed = stripDataUrl(imageBase64);
  const b64 = parsed.base64;
  if (!b64 || b64.length < 64) {
    const err = new Error('请提供有效图片');
    err.status = 400;
    err.code = 'IMAGE_REQUIRED';
    throw err;
  }
  if (b64.length > MAX_IMAGE_CHARS) {
    const err = new Error('图片过大，请靠近物体重拍或压缩后再试');
    err.status = 413;
    err.code = 'IMAGE_TOO_LARGE';
    throw err;
  }

  const mime = normalizeMime(mimeType || parsed.mime || 'image/jpeg');
  const dataUrl = `data:${mime};base64,${b64}`;

  // 用 Qwen3-VL 原生 grounding 格式（bbox_2d / 0–1000），比 0–1 小数准很多
  const prompt = `Locate concrete physical objects in this photo for English learners.

Rules:
1. At most ${MAX_OBJECTS} objects; prioritize clear foreground items (furniture parts, devices, tools, food, etc.)
2. Skip abstract concepts, OCR-only text, and people's names/faces
3. en: common learner English (lowercase nouns / short noun phrases)
4. zh: short Chinese gloss
5. bbox_2d: TIGHT axis-aligned box as [x1,y1,x2,y2] with INTEGERS in 0..1000 (Qwen3-VL normalized space). Origin is TOP-LEFT. x1<x2, y1<y2. The box must tightly cover THAT object only — do not swap objects or guess vaguely
6. Same object once

Return JSON only:
{"objects":[{"en":"light switch","zh":"电灯开关","bbox_2d":[720,80,860,220]}],"scene":"一句话中文场景（可空）"}`;

  const result = await chatCompletion({
    model: config.llm.visionModel,
    temperature: 0,
    maxTokens: 1800,
    jsonMode: true,
    messages: [
      {
        role: 'system',
        content:
          'You are a precise visual grounding model. Return one JSON object only. bbox_2d must be accurate.',
      },
      {
        role: 'user',
        content: [
          { type: 'image_url', image_url: { url: dataUrl } },
          { type: 'text', text: prompt },
        ],
      },
    ],
  });

  const raw = parseJsonContent(result.content, {
    finishReason: result.finishReason,
  });
  const list = Array.isArray(raw?.objects)
    ? raw.objects
    : Array.isArray(raw)
      ? raw
      : [];
  const seen = new Set();
  const objects = [];
  for (const item of list) {
    const en = cleanLemma(
      item?.en || item?.lemma || item?.word || item?.label || '',
    );
    let zh = String(item?.zh || item?.gloss || item?.translation || '')
      .trim()
      .slice(0, 64);
    // 若模型只给了 "label": "door / 门" 这类
    if (!zh && typeof item?.label === 'string' && item.label.includes('/')) {
      const parts = item.label.split('/');
      if (parts.length >= 2) zh = parts.slice(1).join('/').trim().slice(0, 64);
    }
    if (!en || !zh) continue;
    if (seen.has(en)) continue;
    seen.add(en);
    const bbox = normalizeBBox(pickRawBBox(item));
    objects.push({
      en,
      zh,
      lemma: en,
      bbox,
    });
    if (objects.length >= MAX_OBJECTS) break;
  }

  return {
    objects,
    scene: String(raw?.scene || '').trim().slice(0, 120),
    model: result.model,
    latencyMs: result.latencyMs,
  };
}

module.exports = { labelObjects, normalizeBBox };
