import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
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

  File? _imageFile;
  String? _previewPath;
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

  Future<Size?> _decodeSize(File file) async {
    try {
      final bytes = await file.readAsBytes();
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

  Future<void> _pick(ImageSource source) async {
    if (_picking || _labeling) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final x = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 72,
      );
      if (!mounted) return;
      if (x == null) {
        setState(() => _picking = false);
        return;
      }
      final file = File(x.path);
      final size = await _decodeSize(file);
      if (!mounted) return;
      setState(() {
        _imageFile = file;
        _previewPath = x.path;
        _imageSize = size;
        _picking = false;
        _result = null;
        _selected = null;
        _added.clear();
        _error = null;
      });
      await _label(file);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = e is ApiException ? e.message : '无法打开相机或相册';
      });
    }
  }

  Future<void> _label(File file) async {
    setState(() {
      _labeling = true;
      _error = null;
    });
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length > 4_500_000) {
        throw ApiException('图片过大，请靠近物体重拍');
      }
      final b64 = base64Encode(bytes);
      final path = file.path.toLowerCase();
      final mime = path.endsWith('.png')
          ? 'image/png'
          : path.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      final result = await _vision.labelImage(
        imageBase64: b64,
        mimeType: mime,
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
                  path: _previewPath,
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
                    _imageFile == null ? '打开相机' : '再拍一张',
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
    required this.path,
    required this.imageSize,
    required this.labeling,
    required this.objects,
    required this.selectedLemma,
    required this.onSelect,
  });

  final String? path;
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
          child: path == null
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
                          child: Image.file(
                            File(path!),
                            fit: BoxFit.fill,
                            width: fitted.width,
                            height: fitted.height,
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
    final withBox = <VisionObject>[];
    final noBox = <VisionObject>[];
    for (final o in objects) {
      if (o.bbox != null) {
        withBox.add(o);
      } else {
        noBox.add(o);
      }
    }

    final widgets = <Widget>[];
    for (final o in withBox) {
      final b = o.bbox!;
      final left = imageRect.left + b.x1 * imageRect.width;
      final top = imageRect.top + b.y1 * imageRect.height;
      final width = (b.x2 - b.x1) * imageRect.width;
      final height = (b.y2 - b.y1) * imageRect.height;
      final selected = o.lemma == selectedLemma;
      widgets.add(
        Positioned(
          left: left,
          top: top,
          width: width.clamp(24, imageRect.width),
          height: height.clamp(24, imageRect.height),
          child: IgnorePointer(
            ignoring: false,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF7AC70C)
                            : Colors.white.withValues(alpha: 0.85),
                        width: selected ? 2.5 : 1.5,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: -2,
                  child: Transform.translate(
                    offset: const Offset(0, -28),
                    child: _TagChip(
                      object: o,
                      selected: selected,
                      onTap: () => onSelect(o),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 无框时落在图上方一排，避免完全丢失
    for (var i = 0; i < noBox.length; i++) {
      final o = noBox[i];
      final selected = o.lemma == selectedLemma;
      widgets.add(
        Positioned(
          left: imageRect.left + 8 + (i % 3) * 96.0,
          top: imageRect.top + 8 + (i ~/ 3) * 40.0,
          child: _TagChip(
            object: o,
            selected: selected,
            onTap: () => onSelect(o),
          ),
        ),
      );
    }
    return widgets;
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF7AC70C)
              : const Color(0xE60F172A),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: object.en,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : const Color(0xFFF8FAFC),
                    height: 1.15,
                  ),
                ),
                TextSpan(
                  text: '  ${object.zh}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: selected
                        ? Colors.white.withValues(alpha: 0.92)
                        : const Color(0xFFCBD5E1),
                    height: 1.15,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
