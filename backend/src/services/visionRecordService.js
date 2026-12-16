const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { pool } = require('../db');

const UPLOAD_ROOT = path.join(__dirname, '..', '..', 'data', 'vision');

function ensureDir(dir) {
  fs.mkdirSync(dir, { recursive: true });
}

function stripDataUrl(input) {
  const s = String(input || '').trim();
  const m = s.match(/^data:([^;]+);base64,(.+)$/i);
  if (m) {
    return { mime: m[1].toLowerCase(), base64: m[2].replace(/\s/g, '') };
  }
  return { mime: null, base64: s.replace(/\s/g, '') };
}

function extForMime(mime) {
  const m = String(mime || '').toLowerCase();
  if (m.includes('png')) return 'png';
  if (m.includes('webp')) return 'webp';
  return 'jpg';
}

function absoluteImagePath(relpath) {
  const safe = String(relpath || '').replace(/\.\./g, '');
  return path.join(UPLOAD_ROOT, safe);
}

function parseJsonField(raw, fallback) {
  if (raw == null) return fallback;
  if (typeof raw === 'object') return raw;
  try {
    return JSON.parse(String(raw));
  } catch {
    return fallback;
  }
}

function mapRow(row, { includeObjects = true } = {}) {
  const objects = parseJsonField(row.objects_json, []);
  const sceneEnglish = parseJsonField(row.scene_english_json, null);
  const out = {
    id: Number(row.id),
    scene: String(row.scene || ''),
    objectCount: Array.isArray(objects) ? objects.length : 0,
    place: String(sceneEnglish?.place || ''),
    placeZh: String(sceneEnglish?.placeZh || sceneEnglish?.place_zh || ''),
    createdAt: row.created_at,
    hasSceneEnglish: !!sceneEnglish,
  };
  if (includeObjects) {
    out.objects = Array.isArray(objects) ? objects : [];
    out.sceneEnglish = sceneEnglish;
  }
  return out;
}

/**
 * 识物成功后落库：写图片文件 + 记录。
 */
async function createFromLabel({
  userId,
  imageBase64,
  mimeType,
  objects = [],
  scene = '',
}) {
  const parsed = stripDataUrl(imageBase64);
  const b64 = parsed.base64;
  if (!b64 || b64.length < 64) {
    const err = new Error('缺少图片，无法保存记录');
    err.status = 400;
    err.code = 'IMAGE_REQUIRED';
    throw err;
  }

  const mime = String(mimeType || parsed.mime || 'image/jpeg').toLowerCase();
  const buf = Buffer.from(b64, 'base64');
  if (!buf.length) {
    const err = new Error('图片无效');
    err.status = 400;
    err.code = 'IMAGE_INVALID';
    throw err;
  }

  const objectsJson = JSON.stringify(Array.isArray(objects) ? objects : []);
  const [result] = await pool.query(
    `INSERT INTO vision_records (user_id, image_relpath, mime_type, scene, objects_json)
     VALUES (:userId, 'pending', :mimeType, :scene, CAST(:objectsJson AS JSON))`,
    {
      userId,
      mimeType: mime.slice(0, 64),
      scene: String(scene || '').trim().slice(0, 120),
      objectsJson,
    },
  );
  const id = Number(result.insertId);
  const ext = extForMime(mime);
  const relDir = String(userId);
  const relpath = path.join(relDir, `${id}_${crypto.randomBytes(4).toString('hex')}.${ext}`);
  const absDir = path.join(UPLOAD_ROOT, relDir);
  ensureDir(absDir);
  const absPath = absoluteImagePath(relpath);
  fs.writeFileSync(absPath, buf);

  await pool.query(
    `UPDATE vision_records SET image_relpath = :relpath WHERE id = :id AND user_id = :userId`,
    { relpath: relpath.replace(/\\/g, '/'), id, userId },
  );

  return { id };
}

async function updateSceneEnglish(userId, recordId, sceneEnglish) {
  const id = Number(recordId);
  if (!Number.isFinite(id) || id <= 0) {
    const err = new Error('记录无效');
    err.status = 400;
    throw err;
  }
  const [result] = await pool.query(
    `UPDATE vision_records
     SET scene_english_json = CAST(:payload AS JSON)
     WHERE id = :id AND user_id = :userId`,
    {
      id,
      userId,
      payload: JSON.stringify(sceneEnglish || {}),
    },
  );
  if (!result.affectedRows) {
    const err = new Error('记录不存在');
    err.status = 404;
    err.code = 'VISION_RECORD_NOT_FOUND';
    throw err;
  }
  return getById(userId, id);
}

async function listByUser(userId, { limit = 50 } = {}) {
  const lim = Math.min(100, Math.max(1, Number(limit) || 50));
  const [rows] = await pool.query(
    `SELECT id, scene, objects_json, scene_english_json, created_at
     FROM vision_records
     WHERE user_id = :userId
     ORDER BY created_at DESC, id DESC
     LIMIT ${lim}`,
    { userId },
  );
  return rows.map((row) => mapRow(row, { includeObjects: false }));
}

async function getById(userId, recordId) {
  const id = Number(recordId);
  const [rows] = await pool.query(
    `SELECT id, scene, objects_json, scene_english_json, created_at, mime_type, image_relpath
     FROM vision_records
     WHERE id = :id AND user_id = :userId
     LIMIT 1`,
    { id, userId },
  );
  if (!rows[0]) {
    const err = new Error('记录不存在');
    err.status = 404;
    err.code = 'VISION_RECORD_NOT_FOUND';
    throw err;
  }
  return mapRow(rows[0], { includeObjects: true });
}

async function getImageFile(userId, recordId) {
  const id = Number(recordId);
  const [rows] = await pool.query(
    `SELECT image_relpath, mime_type
     FROM vision_records
     WHERE id = :id AND user_id = :userId
     LIMIT 1`,
    { id, userId },
  );
  if (!rows[0]) {
    const err = new Error('记录不存在');
    err.status = 404;
    err.code = 'VISION_RECORD_NOT_FOUND';
    throw err;
  }
  const abs = absoluteImagePath(rows[0].image_relpath);
  if (!fs.existsSync(abs)) {
    const err = new Error('图片文件缺失');
    err.status = 404;
    err.code = 'VISION_IMAGE_MISSING';
    throw err;
  }
  return {
    absPath: abs,
    mimeType: rows[0].mime_type || 'image/jpeg',
  };
}

module.exports = {
  createFromLabel,
  updateSceneEnglish,
  listByUser,
  getById,
  getImageFile,
  UPLOAD_ROOT,
};
