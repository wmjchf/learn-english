import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:app_starter/core/network/api_client.dart';
import 'package:app_starter/core/ui/app_buttons.dart';
import 'package:app_starter/core/ui/app_haptics.dart';
import 'package:app_starter/core/ui/app_toast.dart';
import 'package:app_starter/features/lesson/lesson_tts.dart';
import 'package:app_starter/features/lesson/word_repository.dart';
import 'package:app_starter/features/vision/vision_repository.dart';

/// 单条识物记录详情（只读回看）。
class VisionRecordPage extends StatefulWidget {
  const VisionRecordPage({super.key, required this.recordId});

  final int recordId;

  @override
  State<VisionRecordPage> createState() => _VisionRecordPageState();
}

class _VisionRecordPageState extends State<VisionRecordPage> {
  static const _bg = Color(0xFFF8FAFC);
  static const _text = Color(0xFF0F172A);
  static const _meta = Color(0xFF64748B);
  static const _brand = Color(0xFF7AC70C);

  final _repo = VisionRepository();
  final _words = WordRepository();
  final _tts = LessonTts();

  VisionRecordDetail? _detail;
  Uint8List? _imageBytes;
  Size? _imageSize;
  bool _loading = true;
  String? _error;
  VisionObject? _selected;
  final Set<String> _added = {};
  final Set<String> _adding = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tts.dispose();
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _repo.getRecord(widget.recordId);
      final raw = await _repo.fetchRecordImage(widget.recordId);
      final bytes = Uint8List.fromList(raw);
      final size = await _decodeSize(bytes);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _imageBytes = bytes;
        _imageSize = size;
        _selected = detail.objects.isNotEmpty ? detail.objects.first : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : '加载失败';
      });
    }
  }

  Future<void> _speak(String en) async {
    final t = en.trim();
    if (t.isEmpty) return;
    if (t.split(RegExp(r'\s+')).length <= 3) {
      await _tts.speakWord(t);
    } else {
      await _tts.speak(t);
    }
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
      AppToast.show(context, e is ApiException ? e.message : '加入失败');
    }
  }

  String _placeLabel(VisionSceneEnglish? scene) {
    if (scene == null) return '';
    if (scene.placeZh.isNotEmpty && scene.place.isNotEmpty) {
      return '${scene.placeZh} · ${scene.place}';
    }
    return scene.placeZh.isNotEmpty ? scene.placeZh : scene.place;
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final selected = _selected;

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
          '识物记录',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: _text,
          ),
        ),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        AppFilledButton(
                          onPressed: _load,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    _RecordPhoto(
                      bytes: _imageBytes,
                      imageSize: _imageSize,
                      objects: detail?.objects ?? const [],
                      selectedLemma: selected?.lemma,
                      onSelect: (o) {
                        setState(() => _selected = o);
                        _speak(o.en);
                      },
                    ),
                    if (detail?.scene.isNotEmpty == true) ...[
                      const SizedBox(height: 12),
                      Text(
                        detail!.scene,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: _meta,
                        ),
                      ),
                    ],
                    if (detail != null && detail.objects.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        '识别单词 · ${detail.objects.length}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _text,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final o in detail.objects)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _WordRow(
                            object: o,
                            selected: selected?.lemma == o.lemma,
                            added: _added.contains(o.lemma),
                            adding: _adding.contains(o.lemma),
                            onTap: () {
                              setState(() => _selected = o);
                              _speak(o.en);
                            },
                            onSpeak: () => _speak(o.en),
                            onAdd: () => _addVocab(o),
                          ),
                        ),
                    ],
                    if (detail?.sceneEnglish != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _placeLabel(detail!.sceneEnglish).isEmpty
                            ? '场景英语'
                            : '场景英语 · ${_placeLabel(detail.sceneEnglish)}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _text,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _SceneBlock(
                        scene: detail.sceneEnglish!,
                        onSpeak: _speak,
                      ),
                    ],
                  ],
                ),
    );
  }
}

class _RecordPhoto extends StatelessWidget {
  const _RecordPhoto({
    required this.bytes,
    required this.imageSize,
    required this.objects,
    required this.selectedLemma,
    required this.onSelect,
  });

  final Uint8List? bytes;
  final Size? imageSize;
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
                  child: Icon(Icons.photo_outlined, color: Color(0xFF94A3B8)),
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
                        for (final o in objects)
                          if (o.bbox != null)
                            Positioned(
                              left: fitted.left +
                                  o.bbox!.x1 * fitted.width,
                              top: fitted.top +
                                  o.bbox!.y1 * fitted.height -
                                  28,
                              child: GestureDetector(
                                onTap: () => onSelect(o),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (o.lemma == selectedLemma
                                            ? const Color(0xFF7AC70C)
                                            : Colors.black)
                                        .withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${o.en} · ${o.zh}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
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
}

class _WordRow extends StatelessWidget {
  const _WordRow({
    required this.object,
    required this.selected,
    required this.added,
    required this.adding,
    required this.onTap,
    required this.onSpeak,
    required this.onAdd,
  });

  final VisionObject object;
  final bool selected;
  final bool added;
  final bool adding;
  final VoidCallback onTap;
  final VoidCallback onSpeak;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF0FDF4) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: withHaptic(onTap),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? const Color(0xFFBBF7D0)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      object.en,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if (object.zh.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        object.zh,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: withHaptic(onSpeak),
                icon: const Icon(Icons.volume_up_outlined, size: 20),
                color: const Color(0xFF64748B),
              ),
              TextButton(
                onPressed: added || adding ? null : withHaptic(onAdd),
                child: Text(
                  added ? '已加' : (adding ? '…' : '加入'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: added
                        ? const Color(0xFF94A3B8)
                        : _VisionRecordPageState._brand,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SceneBlock extends StatelessWidget {
  const _SceneBlock({required this.scene, required this.onSpeak});

  final VisionSceneEnglish scene;
  final ValueChanged<String> onSpeak;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (scene.paragraphEn.isNotEmpty) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    scene.paragraphEn,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: withHaptic(() => onSpeak(scene.paragraphEn)),
                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                  color: const Color(0xFF64748B),
                ),
              ],
            ),
            if (scene.paragraphZh.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                scene.paragraphZh,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
            if (scene.lines.isNotEmpty) const SizedBox(height: 12),
          ],
          for (final line in scene.lines) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.en,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      if (line.zh.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          line.zh,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: withHaptic(() => onSpeak(line.en)),
                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                  color: const Color(0xFF64748B),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
