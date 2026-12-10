import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:app_starter/core/network/api_client.dart';
import 'package:app_starter/core/ui/app_haptics.dart';
import 'package:app_starter/core/ui/app_toast.dart';
import 'package:app_starter/features/lesson/word_repository.dart';
import 'package:app_starter/features/vision/vision_repository.dart';

/// 拍照识物：标注叠在照片上（英文+中文），可加入生词本。
class PhotoLabelPage extends StatefulWidget {
  const PhotoLabelPage({super.key});

  @override
  State<PhotoLabelPage> createState() => _PhotoLabelPageState();
}

class _PhotoLabelPageState extends State<PhotoLabelPage> {
  static const _bg = Color(0xFFF8FAFC);
  static const _text = Color(0xFF0F172A);
  static const _meta = Color(0xFF64748B);
  static const _brand = Color(0xFF7AC70C);

  final _picker = ImagePicker();
  final _vision = VisionRepository();
  final _words = WordRepository();
  final _tts = FlutterTts();

  Uint8List? _imageBytes;
  Size? _imageSize;
  bool _picking = false;
  bool _labeling = false;
  String? _error;
  VisionLabelResult? _result;
  VisionObject? _selected;
  final Set<String> _added = {};
  final Set<String> _adding = {};

  @override
  void initState() {
    super.initState();
    _tts.setLanguage('en-US');
    _tts.setSpeechRate(0.45);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pick(ImageSource.camera);
    });
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<Size?> _decodeSize(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final size = Size(img.width.toDouble(), img.height.toDouble());
      img.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }

  /// 矫正 EXIF 方向并压成 JPEG，保证「上传给模型」和「界面显示」是同一像素。
  Future<Uint8List> _normalizeForVision(String path) async {
    final out = await FlutterImageCompress.compressWithFile(
      path,
      quality: 78,
      minWidth: 1280,
      minHeight: 1280,
      autoCorrectionAngle: true,
      keepExif: false,
      format: CompressFormat.jpeg,
    );
    if (out == null || out.isEmpty) {
      throw ApiException('图片处理失败，请重拍');
    }
    return Uint8List.fromList(out);
  }

  Future<void> _pick(ImageSource source) async {
    if (_picking || _labeling) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final x = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (!mounted) return;
      if (x == null) {
        setState(() => _picking = false);
        return;
      }
      final bytes = await _normalizeForVision(x.path);
      final size = await _decodeSize(bytes);
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _imageSize = size;
        _picking = false;
        _result = null;
        _selected = null;
        _added.clear();
        _error = null;
      });
      await _label(bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = e is ApiException ? e.message : '无法打开相机或相册';
      });
    }
  }

  Future<void> _label(Uint8List bytes) async {
    setState(() {
      _labeling = true;
      _error = null;
    });
    try {
      if (bytes.length > 4_500_000) {
        throw ApiException('图片过大，请靠近物体重拍');
      }
      final result = await _vision.labelImage(
        imageBase64: base64Encode(bytes),
        mimeType: 'image/jpeg',
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _labeling = false;
        _selected = result.objects.isNotEmpty ? result.objects.first : null;
        if (result.objects.isEmpty) {
          _error = '没识别到清晰物体，换个角度再拍试试';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _labeling = false;
        _error = e is ApiException ? e.message : '识别失败，请重试';
      });
    }
  }

  Future<void> _speak(String en) async {
    await _tts.stop();
    await _tts.speak(en);
  }

  Future<void> _addVocab(VisionObject o) async {
    if (_adding.contains(o.lemma) || _added.contains(o.lemma)) return;
    setState(() => _adding.add(o.lemma));
    try {
      await _words.markVocab(o.lemma, gloss: o.zh);
      if (!mounted) return;
      setState(() {
        _adding.remove(o.lemma);
        _added.add(o.lemma);
      });
      AppToast.show(context, '已加入生词本');
    } catch (e) {
      if (!mounted) return;
      setState(() => _adding.remove(o.lemma));
      AppToast.show(
        context,
        e is ApiException ? e.message : '加入失败',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final added = selected != null && _added.contains(selected.lemma);
    final adding = selected != null && _adding.contains(selected.lemma);

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.close, color: _text),
          onPressed: withHaptic(() => Navigator.pop(context)),
        ),
        title: const Text(
          '拍照识物',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: _text,
          ),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: (_picking || _labeling)
                ? null
                : withHaptic(() => _pick(ImageSource.gallery)),
            child: const Text(
              '相册',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _brand,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                _LabeledPhoto(
                  bytes: _imageBytes,
                  imageSize: _imageSize,
                  labeling: _labeling,
                  objects: _result?.objects ?? const [],
                  selectedLemma: selected?.lemma,
                  onSelect: (o) {
                    setState(() => _selected = o);
                    _speak(o.en);
                  },
                ),
                if (_result?.scene.isNotEmpty == true) ...[
                  const SizedBox(height: 12),
                  Text(
                    _result!.scene,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: _meta,
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFED7AA)),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: Color(0xFF9A3412),
                      ),
                    ),
                  ),
                ],
                if (_labeling) ...[
                  const SizedBox(height: 20),
                  const Center(
                    child: Text(
                      '正在识别并标注…',
                      style: TextStyle(fontSize: 14, color: _meta),
                    ),
                  ),
                ],
                if (!_labeling &&
                    selected == null &&
                    (_result?.objects.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 12),
                  const Text(
                    '点图上的标签查看读音，并可加入生词本',
                    style: TextStyle(fontSize: 13, color: _meta),
                  ),
                ],
              ],
            ),
          ),
          if (selected != null)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE3E7EE))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected.en,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: _text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            selected.zh,
                            style: const TextStyle(
                              fontSize: 14,
                              color: _meta,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: withHaptic(() => _speak(selected.en)),
                      icon: const Icon(Icons.volume_up_outlined),
                      color: _meta,
                    ),
                    FilledButton(
                      onPressed: added || adding
                          ? null
                          : withHaptic(() => _addVocab(selected)),
                      style: FilledButton.styleFrom(
                        backgroundColor: _brand,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFFE2E8F0),
                        disabledForegroundColor: const Color(0xFF94A3B8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        adding ? '…' : (added ? '已加入' : '加入生词'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                selected == null ? 8 : 0,
                16,
                12,
              ),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: (_picking || _labeling)
                      ? null
                      : withHaptic(() => _pick(ImageSource.camera)),
                  style: FilledButton.styleFrom(
                    backgroundColor: selected == null ? _brand : _text,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _brand.withValues(alpha: 0.4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.photo_camera_outlined, size: 20),
                  label: Text(
                    _imageBytes == null ? '打开相机' : '再拍一张',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LabeledPhoto extends StatelessWidget {
  const _LabeledPhoto({
    required this.bytes,
    required this.imageSize,
    required this.labeling,
    required this.objects,
    required this.selectedLemma,
    required this.onSelect,
  });

  final Uint8List? bytes;
  final Size? imageSize;
  final bool labeling;
  final List<VisionObject> objects;
  final String? selectedLemma;
  final ValueChanged<VisionObject> onSelect;

  @override
  Widget build(BuildContext context) {
    final aspect = (imageSize != null &&
            imageSize!.width > 0 &&
            imageSize!.height > 0)
        ? imageSize!.width / imageSize!.height
        : 4 / 3;

    return AspectRatio(
      aspectRatio: aspect.clamp(0.65, 1.6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(16),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: bytes == null
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.photo_camera_outlined,
                        size: 40,
                        color: Color(0xFF94A3B8),
                      ),
                      SizedBox(height: 10),
                      Text(
                        '对准物体拍照，标注会叠在图上',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final box = constraints.biggest;
                    final fitted = _fitContain(
                      imageSize ?? const Size(4, 3),
                      box,
                    );
                    return Stack(
                      children: [
                        Positioned.fromRect(
                          rect: fitted,
                          child: Image.memory(
                            bytes!,
                            fit: BoxFit.fill,
                            width: fitted.width,
                            height: fitted.height,
                            gaplessPlayback: true,
                          ),
                        ),
                        if (labeling)
                          Positioned.fromRect(
                            rect: fitted,
                            child: const ColoredBox(
                              color: Color(0x660F172A),
                              child: Center(
                                child: SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Color(0xFF7AC70C),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (!labeling)
                          ..._overlayTags(
                            objects: objects,
                            imageRect: fitted,
                            selectedLemma: selectedLemma,
                            onSelect: onSelect,
                          ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  static Rect _fitContain(Size image, Size box) {
    if (image.width <= 0 || image.height <= 0) {
      return Offset.zero & box;
    }
    final scale = (box.width / image.width < box.height / image.height)
        ? box.width / image.width
        : box.height / image.height;
    final w = image.width * scale;
    final h = image.height * scale;
    final left = (box.width - w) / 2;
    final top = (box.height - h) / 2;
    return Rect.fromLTWH(left, top, w, h);
  }

  static List<Widget> _overlayTags({
    required List<VisionObject> objects,
    required Rect imageRect,
    required String? selectedLemma,
    required ValueChanged<VisionObject> onSelect,
  }) {
    if (objects.isEmpty) return const [];

    final layouts = <_CalloutLayout>[];
    for (var i = 0; i < objects.length; i++) {
      final o = objects[i];
      final target = _targetPoint(o, i, imageRect);
      final size = _estimateLabelSize(o);
      final labelOrigin = _placeLabel(
        target: target,
        size: size,
        bounds: imageRect,
        index: i,
        total: objects.length,
      );
      layouts.add(
        _CalloutLayout(
          object: o,
          target: target,
          labelRect: labelOrigin & size,
        ),
      );
    }

    // 简单错开重叠标签
    _nudgeOverlaps(layouts, imageRect);

    return [
      Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(
            painter: _CalloutLinesPainter(layouts: layouts),
          ),
        ),
      ),
      for (final layout in layouts)
        Positioned(
          left: layout.labelRect.left,
          top: layout.labelRect.top,
          child: _CalloutCard(
            object: layout.object,
            selected: layout.object.lemma == selectedLemma,
            onTap: () => onSelect(layout.object),
          ),
        ),
    ];
  }

  static Offset _targetPoint(VisionObject o, int index, Rect imageRect) {
    if (o.bbox != null) {
      final b = o.bbox!;
      return Offset(
        imageRect.left + b.cx * imageRect.width,
        imageRect.top + b.cy * imageRect.height,
      );
    }
    // 无框：散落在图内，仍画引线
    final col = index % 3;
    final row = index ~/ 3;
    return Offset(
      imageRect.left + imageRect.width * (0.25 + col * 0.25),
      imageRect.top + imageRect.height * (0.3 + row * 0.2),
    );
  }

  static Size _estimateLabelSize(VisionObject o) {
    // 用 TextPainter 量真实宽高，避免省略号 / 引线对不齐
    const enStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1.15,
    );
    const zhStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      height: 1.15,
    );
    final en = TextPainter(
      text: TextSpan(text: o.en, style: enStyle),
      textDirection: TextDirection.ltr,
      maxLines: null,
    )..layout(maxWidth: 240);
    final zh = TextPainter(
      text: TextSpan(text: o.zh, style: zhStyle),
      textDirection: TextDirection.ltr,
      maxLines: null,
    )..layout(maxWidth: 240);
    final w = (en.width > zh.width ? en.width : zh.width) + 20;
    final h = en.height + zh.height + 16;
    en.dispose();
    zh.dispose();
    return Size(w.clamp(72.0, 260.0), h.clamp(40.0, 96.0));
  }

  static Offset _placeLabel({
    required Offset target,
    required Size size,
    required Rect bounds,
    required int index,
    required int total,
  }) {
    // 默认放在目标点上方；空间不够则下方；左右按序号微偏
    final side = (index % 2 == 0) ? -1.0 : 1.0;
    final dx = side * (12.0 + (index % 3) * 8.0);
    var left = target.dx - size.width / 2 + dx;
    var top = target.dy - size.height - 28;

    if (top < bounds.top + 4) {
      top = target.dy + 22;
    }
    left = left.clamp(bounds.left + 4, bounds.right - size.width - 4);
    top = top.clamp(bounds.top + 4, bounds.bottom - size.height - 4);
    return Offset(left, top);
  }

  static void _nudgeOverlaps(List<_CalloutLayout> layouts, Rect bounds) {
    for (var pass = 0; pass < 3; pass++) {
      for (var i = 0; i < layouts.length; i++) {
        for (var j = i + 1; j < layouts.length; j++) {
          final a = layouts[i].labelRect;
          final b = layouts[j].labelRect;
          if (!a.inflate(6).overlaps(b.inflate(6))) continue;
          final shift = (a.height + 10) / 2;
          var aj = layouts[j];
          var nextTop = aj.labelRect.top + shift;
          nextTop = nextTop.clamp(
            bounds.top + 4,
            bounds.bottom - aj.labelRect.height - 4,
          );
          layouts[j] = _CalloutLayout(
            object: aj.object,
            target: aj.target,
            labelRect: Rect.fromLTWH(
              aj.labelRect.left,
              nextTop,
              aj.labelRect.width,
              aj.labelRect.height,
            ),
          );
        }
      }
    }
  }
}

class _CalloutLayout {
  const _CalloutLayout({
    required this.object,
    required this.target,
    required this.labelRect,
  });

  final VisionObject object;
  final Offset target;
  final Rect labelRect;
}

class _CalloutLinesPainter extends CustomPainter {
  _CalloutLinesPainter({required this.layouts});

  final List<_CalloutLayout> layouts;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0xFFE11D48)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dot = Paint()
      ..color = const Color(0xFFE11D48)
      ..style = PaintingStyle.fill;

    for (final layout in layouts) {
      final from = Offset(
        layout.labelRect.center.dx,
        layout.labelRect.bottom,
      );
      final to = layout.target;
      // 标签在目标下方时，从顶边引出
      final start = layout.labelRect.center.dy > to.dy
          ? Offset(layout.labelRect.center.dx, layout.labelRect.top)
          : from;
      canvas.drawLine(start, to, line);
      canvas.drawCircle(to, 2.6, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _CalloutLinesPainter oldDelegate) =>
      oldDelegate.layouts != layouts;
}

/// 参考图样式：白底卡片，上英文下中文，完整显示不省略。
class _CalloutCard extends StatelessWidget {
  const _CalloutCard({
    required this.object,
    required this.selected,
    required this.onTap,
  });

  final VisionObject object;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: withHaptic(onTap, select: true),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? const Color(0xFF7AC70C)
                : const Color(0x22000000),
            width: selected ? 1.6 : 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                object.en,
                textAlign: TextAlign.center,
                softWrap: true,
                overflow: TextOverflow.visible,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                object.zh,
                textAlign: TextAlign.center,
                softWrap: true,
                overflow: TextOverflow.visible,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  height: 1.15,
                  color: Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
