const config = require('../config');
const { chatCompletion, parseJsonContent } = require('./llmClient');

/**
 * 根据识物结果生成场景地道英语（短段 + 实用句）。
 * @param {{ scene?: string, objects?: Array<{en?: string, zh?: string}> }} input
 */
async function generateSceneEnglish({ scene = '', objects = [] } = {}) {
  if (!config.llm.apiKey) {
    const err = new Error('未配置 LLM');
    err.status = 500;
    err.code = 'LLM_NOT_CONFIGURED';
    throw err;
  }

  const words = (Array.isArray(objects) ? objects : [])
    .map((o) => {
      const en = String(o?.en || o?.lemma || '').trim();
      const zh = String(o?.zh || '').trim();
      if (!en) return null;
      return zh ? `${en} (${zh})` : en;
    })
    .filter(Boolean)
    .slice(0, 24);

  if (!words.length && !String(scene || '').trim()) {
    const err = new Error('缺少场景或单词');
    err.status = 400;
    err.code = 'SCENE_INPUT_REQUIRED';
    throw err;
  }

  const prompt = `You write idiomatic situational English for language learners, based on a photo recognition result.

Scene hint (may be Chinese or empty): ${String(scene || '').trim() || '(infer from words)'}
Recognized words: ${words.join(', ') || '(none)'}

Infer what place/situation this is (airport, supermarket, restaurant, park/scenery, office, home, street, etc.).

Return JSON only:
{
  "place": "short English place label, e.g. supermarket / airport / scenic view",
  "placeZh": "中文场景名",
  "paragraphEn": "1 short paragraph (2–4 sentences) of natural English that fits this situation. For daily places: what people typically say/do there (check-in, checkout, takeaway…). For scenery/nature: a tasteful, idiomatic reflection — not forced classical poetry translation unless it truly fits; prefer natural modern English with feeling.",
  "paragraphZh": "对应中文大意，简洁",
  "lines": [
    {"en":"idiomatic useful sentence for this scene","zh":"中文"},
    {"en":"...","zh":"..."}
  ]
}

Rules:
1. English must sound native, not textbook Chinglish
2. lines: 4–6 sentences, practical for the scene; lightly weave in some recognized words when natural
3. Do NOT list the vocabulary; write living language
4. Keep paragraphEn under 80 words; each line under 20 words`;

  const result = await chatCompletion({
    model: config.llm.model,
    temperature: 0.55,
    maxTokens: 1200,
    jsonMode: true,
    enableThinking: false,
    messages: [
      {
        role: 'system',
        content:
          'You are a native-level English writing coach for Chinese learners. Return one JSON object only.',
      },
      { role: 'user', content: prompt },
    ],
  });

  const raw = parseJsonContent(result.content, {
    finishReason: result.finishReason,
  });

  const linesRaw = Array.isArray(raw?.lines) ? raw.lines : [];
  const lines = [];
  for (const item of linesRaw) {
    const en = String(item?.en || '').trim();
    const zh = String(item?.zh || '').trim();
    if (!en) continue;
    lines.push({ en: en.slice(0, 160), zh: zh.slice(0, 80) });
    if (lines.length >= 6) break;
  }

  return {
    place: String(raw?.place || '').trim().slice(0, 48),
    placeZh: String(raw?.placeZh || raw?.place_zh || '')
      .trim()
      .slice(0, 32),
    paragraphEn: String(raw?.paragraphEn || raw?.paragraph_en || '')
      .trim()
      .slice(0, 600),
    paragraphZh: String(raw?.paragraphZh || raw?.paragraph_zh || '')
      .trim()
      .slice(0, 240),
    lines,
    model: result.model,
    latencyMs: result.latencyMs,
  };
}

module.exports = { generateSceneEnglish };
