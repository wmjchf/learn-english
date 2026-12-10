const config = require('../config');
const { chatCompletion, parseJsonContent } = require('./llmClient');

const MAX_OBJECTS = 10;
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
 * 归一化框到 0–1 的 {x1,y1,x2,y2}。兼容 0–1 / 0–100 / 0–1000 / xywh。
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
  const max = Math.max(a, b, c, d);
  if (max > 1.5 && max <= 100.5) {
    a /= 100;
    b /= 100;
    c /= 100;
    d /= 100;
  } else if (max > 100.5) {
    a /= 1000;
    b /= 1000;
    c /= 1000;
    d /= 1000;
  }

  let x1 = clamp01(Math.min(a, c));
  let y1 = clamp01(Math.min(b, d));
  let x2 = clamp01(Math.max(a, c));
  let y2 = clamp01(Math.max(b, d));
  if (x2 - x1 < 0.02) {
    x1 = clamp01(x1 - 0.03);
    x2 = clamp01(x2 + 0.03);
  }
  if (y2 - y1 < 0.02) {
    y1 = clamp01(y1 - 0.03);
    y2 = clamp01(y2 + 0.03);
  }
  return { x1, y1, x2, y2 };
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

  const prompt = `你是英语学习助手。请识别照片里清晰可见、适合学英语的物体/物品（不要抽象概念、不要纯文字 OCR、不要人物姓名）。

规则：
1. 最多 ${MAX_OBJECTS} 个，按显眼程度排序
2. en 用常见可学英文词（名词为主，小写；短语用空格，如 "coffee cup"）
3. zh 给简洁中文译名
4. bbox 必须给物体在图中的位置，格式 [x1,y1,x2,y2]，均为相对整图的 0~1 小数（左上为原点）
5. 同一物体只列一次；太小/模糊的跳过
6. 只返回 JSON：{"objects":[{"en":"...","zh":"...","bbox":[0.1,0.2,0.4,0.5]}],"scene":"一句话场景（中文，可空）"}`;

  const result = await chatCompletion({
    model: config.llm.visionModel,
    temperature: 0.15,
    maxTokens: 1800,
    jsonMode: true,
    messages: [
      {
        role: 'system',
        content: 'Return one JSON object only.',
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
  const list = Array.isArray(raw?.objects) ? raw.objects : [];
  const seen = new Set();
  const objects = [];
  for (const item of list) {
    const en = cleanLemma(item?.en || item?.lemma || item?.word);
    const zh = String(item?.zh || item?.gloss || item?.translation || '')
      .trim()
      .slice(0, 64);
    if (!en || !zh) continue;
    if (seen.has(en)) continue;
    seen.add(en);
    const bbox = normalizeBBox(
      item?.bbox || item?.box || item?.bounding_box || item?.boundingBox,
    );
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
