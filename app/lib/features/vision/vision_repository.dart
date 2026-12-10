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

class VisionRepository {
  VisionRepository({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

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
}
