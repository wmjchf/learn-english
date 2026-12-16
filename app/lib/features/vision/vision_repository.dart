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
    this.recordId,
  });

  final List<VisionObject> objects;
  final String scene;
  final int? recordId;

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
    final rid = json?['recordId'] ?? json?['record_id'];
    return VisionLabelResult(
      objects: list,
      scene: (json?['scene'] as String? ?? '').trim(),
      recordId: rid is num ? rid.toInt() : int.tryParse('$rid'),
    );
  }
}

class VisionRecordSummary {
  const VisionRecordSummary({
    required this.id,
    required this.objectCount,
    this.scene = '',
    this.place = '',
    this.placeZh = '',
    this.createdAt,
    this.hasSceneEnglish = false,
  });

  final int id;
  final int objectCount;
  final String scene;
  final String place;
  final String placeZh;
  final DateTime? createdAt;
  final bool hasSceneEnglish;

  String get title {
    if (placeZh.isNotEmpty) return placeZh;
    if (place.isNotEmpty) return place;
    if (scene.isNotEmpty) return scene;
    return '识物记录';
  }

  factory VisionRecordSummary.fromJson(Map<String, dynamic>? json) {
    final rawAt = json?['createdAt'] ?? json?['created_at'];
    DateTime? at;
    if (rawAt is String && rawAt.isNotEmpty) {
      at = DateTime.tryParse(rawAt)?.toLocal();
    }
    return VisionRecordSummary(
      id: (json?['id'] as num?)?.toInt() ?? 0,
      objectCount: (json?['objectCount'] as num?)?.toInt() ??
          (json?['object_count'] as num?)?.toInt() ??
          0,
      scene: (json?['scene'] as String? ?? '').trim(),
      place: (json?['place'] as String? ?? '').trim(),
      placeZh: ((json?['placeZh'] ?? json?['place_zh']) as String? ?? '')
          .trim(),
      createdAt: at,
      hasSceneEnglish: json?['hasSceneEnglish'] == true ||
          json?['has_scene_english'] == true,
    );
  }
}

class VisionRecordDetail {
  const VisionRecordDetail({
    required this.id,
    required this.objects,
    this.scene = '',
    this.sceneEnglish,
    this.createdAt,
  });

  final int id;
  final List<VisionObject> objects;
  final String scene;
  final VisionSceneEnglish? sceneEnglish;
  final DateTime? createdAt;

  factory VisionRecordDetail.fromJson(Map<String, dynamic>? json) {
    final raw = json?['objects'];
    final list = <VisionObject>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final o = VisionObject.fromJson(Map<String, dynamic>.from(item));
          if (o.en.isNotEmpty) list.add(o);
        }
      }
    }
    final rawAt = json?['createdAt'] ?? json?['created_at'];
    DateTime? at;
    if (rawAt is String && rawAt.isNotEmpty) {
      at = DateTime.tryParse(rawAt)?.toLocal();
    }
    final sceneRaw = json?['sceneEnglish'] ?? json?['scene_english'];
    return VisionRecordDetail(
      id: (json?['id'] as num?)?.toInt() ?? 0,
      objects: list,
      scene: (json?['scene'] as String? ?? '').trim(),
      sceneEnglish: sceneRaw is Map
          ? VisionSceneEnglish.fromJson(Map<String, dynamic>.from(sceneRaw))
          : null,
      createdAt: at,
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
    int? recordId,
  }) async {
    final json = await _api.post(
      '/api/vision/scene-english',
      body: {
        'scene': scene,
        'objects': objects.map((o) => o.toJson()).toList(),
        'recordId': ?recordId,
      },
      authed: true,
    );
    return VisionSceneEnglish.fromJson(json);
  }

  Future<List<VisionRecordSummary>> listRecords() async {
    final json = await _api.get('/api/vision/records', authed: true);
    final raw = json['items'];
    final list = <VisionRecordSummary>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final row = VisionRecordSummary.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (row.id > 0) list.add(row);
        }
      }
    }
    return list;
  }

  Future<VisionRecordDetail> getRecord(int id) async {
    final json = await _api.get('/api/vision/records/$id', authed: true);
    final item = json['item'];
    if (item is! Map) {
      throw ApiException('记录不存在', statusCode: 404);
    }
    return VisionRecordDetail.fromJson(Map<String, dynamic>.from(item));
  }

  Future<List<int>> fetchRecordImage(int id) {
    return _api.getBytes('/api/vision/records/$id/image', authed: true);
  }
}
