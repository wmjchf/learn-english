require('dotenv').config();

module.exports = {
  port: Number(process.env.PORT) || 3001,
  mysql: {
    host: process.env.MYSQL_HOST || '127.0.0.1',
    port: Number(process.env.MYSQL_PORT) || 3306,
    user: process.env.MYSQL_USER || 'root',
    password: process.env.MYSQL_PASSWORD || '',
    database: process.env.MYSQL_DATABASE || 'app_starter',
  },
  auth: {
    jwtSecret: process.env.JWT_SECRET || 'dev-change-me',
    jwtAccessExpires: process.env.JWT_ACCESS_EXPIRES || '7d',
    refreshExpiresDays: Number(process.env.REFRESH_EXPIRES_DAYS) || 30,
    smsDevMode: process.env.SMS_DEV_MODE !== 'false',
    smsDevCode: process.env.SMS_DEV_CODE || '123456',
    // 审核/特殊登录白名单：该号不发短信，固定码 smsReviewCode（对齐 collection-app）
    smsReviewPhone: process.env.SMS_REVIEW_PHONE || '15868843247',
    smsReviewCode: process.env.SMS_REVIEW_CODE || '888888',
  },
  aliyun: {
    accessKeyId: process.env.ALIYUN_ACCESS_KEY_ID || '',
    accessKeySecret: process.env.ALIYUN_ACCESS_KEY_SECRET || '',
    signName: process.env.ALIYUN_SMS_SIGN_NAME || '',
    templateCode: process.env.ALIYUN_SMS_TEMPLATE_CODE || '',
    templateParam:
      process.env.ALIYUN_SMS_TEMPLATE_PARAM ||
      JSON.stringify({ code: '##code##', min: '5' }),
  },
  llm: {
    apiKey:
      process.env.DASHSCOPE_API_KEY || process.env.LLM_API_KEY || '',
    baseUrl: (
      process.env.DASHSCOPE_BASE_URL ||
      process.env.LLM_API_BASE ||
      'https://dashscope.aliyuncs.com/compatible-mode/v1'
    ).replace(/\/$/, ''),
    model:
      process.env.ALIYUN_AI_MODEL || process.env.LLM_MODEL || 'qwen3.8-27b',
    /** 拍照识物用视觉模型（DashScope 兼容模式） */
    visionModel:
      process.env.VISION_MODEL ||
      process.env.ALIYUN_VISION_MODEL ||
      'qwen3-vl-plus',
    timeoutMs: Number(process.env.LLM_TIMEOUT_MS) || 180000,
    /** false=关闭 Qwen3 思考链（成文场景） */
    enableThinking: process.env.LLM_ENABLE_THINKING === 'true',
  },
  generate: {
    dailyQuota: Number(process.env.GENERATE_DAILY_QUOTA) || 1,
    retryMax: Number(process.env.LESSON_RETRY_MAX) || 2,
  },
  /** 拍照识物每日次数（按用户时区日期） */
  vision: {
    dailyQuota: Number(process.env.VISION_DAILY_QUOTA) || 3,
  },
  /** 百炼 Qwen-TTS（朗读） */
  tts: {
    model: process.env.TTS_MODEL || 'qwen3-tts-flash',
    voice: process.env.TTS_VOICE || 'Cherry',
    languageType: process.env.TTS_LANGUAGE_TYPE || 'English',
  },
  /** 官网数据后台口令（/admin） */
  admin: {
    token: process.env.ADMIN_TOKEN || '',
  },
};
