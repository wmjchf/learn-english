import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:app_starter/core/network/api_client.dart';
import 'package:app_starter/core/ui/app_haptics.dart';
import 'package:app_starter/core/ui/app_toast.dart';
import 'package:app_starter/features/lesson/lesson_tts.dart';
import 'package:app_starter/features/lesson/word_repository.dart';
import 'package:app_starter/features/vision/labeled_photo_view.dart';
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
  final _tts = LessonTts();
  final _photoKey = GlobalKey();

  Uint8List? _imageBytes;
  Size? _imageSize;
  bool _picking = false;
  bool _labeling = false;
  bool _saving = false;
  bool _sceneLoading = false;
  String? _error;
  String? _sceneError;
  VisionLabelResult? _result;
  VisionSceneEnglish? _scene;
  VisionObject? _selected;
  /// 图上实际画出来的标签（避让丢弃的不进列表）
  List<VisionObject> _visibleObjects = const [];
  final Set<String> _added = {};
  final Set<String> _adding = {};
  /// null=未知；false 时拦截拍照/相册，不展示剩余次数。
  bool? _canUseToday;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final ok = await _ensureQuota();
      if (!mounted) return;
      if (ok) {
        await _pick(ImageSource.camera);
      }
    });
  }

  Future<bool> _ensureQuota({bool forceRefresh = false}) async {
    if (!forceRefresh && _canUseToday == false) {
      _showExhausted();
      return false;
    }
    try {
      final ok = await _vision.canUseToday();
      if (!mounted) return false;
      _canUseToday = ok;
      if (!ok) {
        _showExhausted();
        return false;
      }
      return true;
    } catch (_) {
      // 配额接口失败时不阻断，交给识别接口兜底
      return true;
    }
  }

  void _showExhausted() {
    setState(() {
      _error = VisionRepository.exhaustedHint;
    });
    AppToast.show(context, VisionRepository.exhaustedHint);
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

  /// 矫正 EXIF 方向并压成 JPEG，保证「上传给模型」和「界面显示」是同一像素。
  Future<Uint8List> _normalizeForVision(String path) async {
    final out = await FlutterImageCompress.compressWithFile(
      path,
      // 略保细节，方便密集场景（蔬果货架等）识别
      quality: 85,
      minWidth: 1600,
      minHeight: 1600,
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
    final ok = await _ensureQuota(forceRefresh: true);
    if (!ok || !mounted) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final x = await _picker.pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 90,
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
        _scene = null;
        _sceneError = null;
        _sceneLoading = false;
        _selected = null;
        _visibleObjects = const [];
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
        _visibleObjects = const [];
        _selected = null;
        if (result.objects.isEmpty) {
          _error = '没识别到清晰物体，换个角度再拍试试';
        }
      });
      if (result.objects.isNotEmpty) {
        await _loadSceneEnglish(result);
      }
    } catch (e) {
      if (!mounted) return;
      final exhausted = e is ApiException &&
          (e.code == 'VISION_QUOTA_EXCEEDED' || e.statusCode == 402);
      if (exhausted) {
        _canUseToday = false;
        setState(() {
          _labeling = false;
          _error = VisionRepository.exhaustedHint;
        });
        AppToast.show(context, VisionRepository.exhaustedHint);
        return;
      }
      setState(() {
        _labeling = false;
        _error = e is ApiException ? e.message : '识别失败，请重试';
      });
    }
  }

  Future<void> _loadSceneEnglish(VisionLabelResult result) async {
    setState(() {
      _sceneLoading = true;
      _sceneError = null;
      _scene = null;
    });
    try {
      final scene = await _vision.sceneEnglish(
        objects: result.objects,
        scene: result.scene,
        recordId: result.recordId,
      );
      if (!mounted) return;
      setState(() {
        _scene = scene;
        _sceneLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sceneLoading = false;
        _sceneError = e is ApiException ? e.message : '场景英语生成失败';
      });
    }
  }

  Future<void> _speak(String en) async {
    final t = en.trim();
    if (t.isEmpty) return;
    // 短词系统 TTS；稍长句子走云端朗读更稳
    if (t.split(RegExp(r'\s+')).length <= 3) {
      await _tts.speakWord(t);
    } else {
      await _tts.speak(t);
    }
  }

  Future<void> _savePhoto() async {
    if (_imageBytes == null || _saving || _labeling) return;
    setState(() => _saving = true);
    try {
      final has = await Gal.hasPermission();
      if (!has) {
        final ok = await Gal.requestPermission();
        if (!ok) {
          if (mounted) AppToast.show(context, '需要相册权限才能保存');
          return;
        }
      }

      Uint8List bytes;
      final boundary =
          _photoKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary != null && boundary.hasSize) {
        final image = await boundary.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data == null) {
          throw StateError('capture failed');
        }
        bytes = data.buffer.asUint8List();
      } else {
        bytes = _imageBytes!;
      }

      final name = 'youxi_${DateTime.now().millisecondsSinceEpoch}';
      await Gal.putImageBytes(bytes, name: name);
      if (mounted) AppToast.show(context, '已保存到相册');
    } on GalException catch (e) {
      if (!mounted) return;
      final msg = switch (e.type) {
        GalExceptionType.permissionDenied => '需要相册权限才能保存',
        GalExceptionType.notEnoughSpace => '存储空间不足',
        GalExceptionType.notSupportedFormat => '图片格式不支持保存',
        GalExceptionType.unexpected => '保存失败，请重试',
      };
      AppToast.show(context, msg);
    } catch (_) {
      if (mounted) AppToast.show(context, '保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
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
      AppToast.show(
        context,
        e is ApiException ? e.message : '加入失败',
      );
    }
  }

  String _scenePlaceLabel(VisionSceneEnglish? scene) {
    if (scene == null) return '';
    if (scene.placeZh.isNotEmpty && scene.place.isNotEmpty) {
      return '${scene.placeZh} · ${scene.place}';
    }
    return scene.placeZh.isNotEmpty ? scene.placeZh : scene.place;
  }

  void _onVisibleObjects(List<VisionObject> visible) {
    final next = visible.map((o) => o.lemma).join('|');
    final prev = _visibleObjects.map((o) => o.lemma).join('|');
    if (next == prev) return;
    setState(() {
      _visibleObjects = List<VisionObject>.from(visible);
      if (_selected == null ||
          !_visibleObjects.any((o) => o.lemma == _selected!.lemma)) {
        _selected = _visibleObjects.isNotEmpty ? _visibleObjects.first : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final busy = _picking || _labeling || _saving;
    final listWords = _visibleObjects;
    final canSave = _imageBytes != null && !_labeling && !_saving;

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
            onPressed: busy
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
                LabeledPhotoView(
                  captureKey: _photoKey,
                  bytes: _imageBytes,
                  imageSize: _imageSize,
                  labeling: _labeling,
                  objects: _result?.objects ?? const [],
                  selectedLemma: selected?.lemma,
                  onSelect: (o) {
                    setState(() => _selected = o);
                    _speak(o.en);
                  },
                  onVisibleObjects: _onVisibleObjects,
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
                if (!_labeling && listWords.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _SectionTitle(
                    title: '识别单词',
                    subtitle: '共 ${listWords.length} 个',
                  ),
                  const SizedBox(height: 10),
                  for (final o in listWords)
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
                if (!_labeling &&
                    (_result?.objects.isNotEmpty ?? false) &&
                    (_sceneLoading ||
                        _sceneError != null ||
                        _scene != null)) ...[
                  const SizedBox(height: 16),
                  _SectionTitle(
                    title: '场景英语',
                    subtitle: _scenePlaceLabel(_scene),
                  ),
                  const SizedBox(height: 10),
                  if (_sceneLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          '正在生成场景英语…',
                          style: TextStyle(fontSize: 14, color: _meta),
                        ),
                      ),
                    ),
                  if (_sceneError != null)
                    Text(
                      _sceneError!,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF9A3412),
                      ),
                    ),
                  if (!_sceneLoading && _scene != null)
                    _SceneEnglishBlock(
                      scene: _scene!,
                      onSpeak: _speak,
                    ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: busy
                            ? null
                            : withHaptic(() => _pick(ImageSource.camera)),
                        style: FilledButton.styleFrom(
                          backgroundColor: _brand,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              _brand.withValues(alpha: 0.4),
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
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: canSave
                            ? withHaptic(_savePhoto)
                            : null,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _text,
                          disabledForegroundColor:
                              _meta.withValues(alpha: 0.5),
                          side: BorderSide(
                            color: canSave
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFFE2E8F0),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: _meta,
                                ),
                              )
                            : const Icon(Icons.download_outlined, size: 20),
                        label: Text(
                          _saving ? '保存中' : '保存图片',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.subtitle = ''});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _PhotoLabelPageState._text,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: _PhotoLabelPageState._meta,
              ),
            ),
          ),
        ],
      ],
    );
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
        onTap: withHaptic(onTap, select: true),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? const Color(0xFF86EFAC)
                  : const Color(0xFFE3E7EE),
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
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? const Color(0xFF3F7D00)
                            : _PhotoLabelPageState._text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      object.zh,
                      style: const TextStyle(
                        fontSize: 13,
                        color: _PhotoLabelPageState._meta,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: withHaptic(onSpeak),
                icon: const Icon(Icons.volume_up_outlined, size: 20),
                color: _PhotoLabelPageState._meta,
              ),
              TextButton(
                onPressed: added || adding ? null : withHaptic(onAdd),
                style: TextButton.styleFrom(
                  foregroundColor: _PhotoLabelPageState._brand,
                  disabledForegroundColor: const Color(0xFF94A3B8),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  adding ? '…' : (added ? '已加入' : '加入'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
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

class _SceneEnglishBlock extends StatelessWidget {
  const _SceneEnglishBlock({
    required this.scene,
    required this.onSpeak,
  });

  final VisionSceneEnglish scene;
  final Future<void> Function(String en) onSpeak;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scene.paragraphEn.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE3E7EE)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scene.paragraphEn,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                          color: _PhotoLabelPageState._text,
                        ),
                      ),
                      if (scene.paragraphZh.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          scene.paragraphZh,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: _PhotoLabelPageState._meta,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: withHaptic(() => onSpeak(scene.paragraphEn)),
                  icon: const Icon(Icons.volume_up_outlined, size: 20),
                  color: _PhotoLabelPageState._meta,
                ),
              ],
            ),
          ),
        if (scene.lines.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            '实用句子',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _PhotoLabelPageState._meta,
            ),
          ),
          const SizedBox(height: 8),
          for (final line in scene.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE3E7EE)),
                ),
                child: Row(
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
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                              color: _PhotoLabelPageState._text,
                            ),
                          ),
                          if (line.zh.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              line.zh,
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: _PhotoLabelPageState._meta,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: withHaptic(() => onSpeak(line.en)),
                      icon: const Icon(Icons.volume_up_outlined, size: 20),
                      color: _PhotoLabelPageState._meta,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
