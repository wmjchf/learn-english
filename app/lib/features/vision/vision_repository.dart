import 'package:app_starter/core/network/api_client.dart';

class VisionBBox {
  const VisionBBox({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });

  final double x1;
  final double y1;
  final double x2;
  final double y2;

  double get cx => (x1 + x2) / 2;
  double get cy => (y1 + y2) / 2;

  factory VisionBBox.fromJson(dynamic raw) {
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      return VisionBBox(
        x1: (m['x1'] as num?)?.toDouble() ?? 0,
        y1: (m['y1'] as num?)?.toDouble() ?? 0,
        x2: (m['x2'] as num?)?.toDouble() ?? 0,
        y2: (m['y2'] as num?)?.toDouble() ?? 0,
      );
    }
    if (raw is List && raw.length >= 4) {
      return VisionBBox(
        x1: (raw[0] as num?)?.toDouble() ?? 0,
        y1: (raw[1] as num?)?.toDouble() ?? 0,
        x2: (raw[2] as num?)?.toDouble() ?? 0,
        y2: (raw[3] as num?)?.toDouble() ?? 0,
      );
    }
    return const VisionBBox(x1: 0, y1: 0, x2: 0, y2: 0);
  }
}

class VisionObject {
  const VisionObject({
    required this.en,
    required this.zh,
    required this.lemma,
    this.bbox,
  });

  final String en;
  final String zh;
  final String lemma;
  final VisionBBox? bbox;

  factory VisionObject.fromJson(Map<String, dynamic>? json) {
    final en = (json?['en'] as String? ?? '').trim();
    final lemma = (json?['lemma'] as String? ?? en).trim();
    VisionBBox? bbox;
    final rawBox =
        json?['bbox_2d'] ?? json?['bbox2d'] ?? json?['bbox'] ?? json?['box'];
    if (rawBox != null) {
      final b = VisionBBox.fromJson(rawBox);
      if (b.x2 > b.x1 && b.y2 > b.y1) bbox = b;
    }
    return VisionObject(
      en: en,
      zh: (json?['zh'] as String? ?? '').trim(),
      lemma: lemma.isNotEmpty ? lemma : en,
      bbox: bbox,
    );
  }

  Map<String, dynamic> toJson() => {
        'en': en,
        'zh': zh,
        'lemma': lemma,
      };
}

class VisionLabelResult {
  const VisionLabelResult({
    required this.objects,
    this.scene = '',
  });

  final List<VisionObject> objects;
  final String scene;

  factory VisionLabelResult.fromJson(Map<String, dynamic>? json) {
    final raw = json?['objects'];
    final list = <VisionObject>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final o = VisionObject.fromJson(Map<String, dynamic>.from(item));
          if (o.en.isNotEmpty && o.zh.isNotEmpty) list.add(o);
        }
      }
    }
    return VisionLabelResult(
      objects: list,
      scene: (json?['scene'] as String? ?? '').trim(),
    );
  }
}

class VisionSceneLine {
  const VisionSceneLine({required this.en, required this.zh});

  final String en;
  final String zh;

  factory VisionSceneLine.fromJson(Map<String, dynamic>? json) {
    return VisionSceneLine(
      en: (json?['en'] as String? ?? '').trim(),
      zh: (json?['zh'] as String? ?? '').trim(),
    );
  }
}

class VisionSceneEnglish {
  const VisionSceneEnglish({
    this.place = '',
    this.placeZh = '',
    this.paragraphEn = '',
    this.paragraphZh = '',
    this.lines = const [],
  });

  final String place;
  final String placeZh;
  final String paragraphEn;
  final String paragraphZh;
  final List<VisionSceneLine> lines;

  factory VisionSceneEnglish.fromJson(Map<String, dynamic>? json) {
    final raw = json?['lines'];
    final lines = <VisionSceneLine>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final line = VisionSceneLine.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (line.en.isNotEmpty) lines.add(line);
        }
      }
    }
    return VisionSceneEnglish(
      place: (json?['place'] as String? ?? '').trim(),
      placeZh: ((json?['placeZh'] ?? json?['place_zh']) as String? ?? '')
          .trim(),
      paragraphEn:
          ((json?['paragraphEn'] ?? json?['paragraph_en']) as String? ?? '')
              .trim(),
      paragraphZh:
          ((json?['paragraphZh'] ?? json?['paragraph_zh']) as String? ?? '')
              .trim(),
      lines: lines,
    );
  }
}

class VisionRepository {
  VisionRepository({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  static const exhaustedHint = '今日用量已耗尽，明日自动刷新，请明天再来';

  /// 是否还能识物（不用于展示剩余次数）。
  Future<bool> canUseToday() async {
    final json = await _api.get('/api/vision/quota', authed: true);
    return json['canUse'] == true;
  }

  Future<VisionLabelResult> labelImage({
    required String imageBase64,
    String mimeType = 'image/jpeg',
  }) async {
    final json = await _api.post(
      '/api/vision/label',
      body: {
        'imageBase64': imageBase64,
        'mimeType': mimeType,
      },
      authed: true,
    );
    return VisionLabelResult.fromJson(json);
  }

  Future<VisionSceneEnglish> sceneEnglish({
    required List<VisionObject> objects,
    String scene = '',
  }) async {
    final json = await _api.post(
      '/api/vision/scene-english',
      body: {
        'scene': scene,
        'objects': objects.map((o) => o.toJson()).toList(),
      },
      authed: true,
    );
    return VisionSceneEnglish.fromJson(json);
  }
}
