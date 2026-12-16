import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:app_starter/core/ui/app_haptics.dart';
import 'package:app_starter/features/vision/vision_repository.dart';

/// 识物照片 + 标注叠层（识物页 / 历史详情共用，保证定位一致）。
class LabeledPhotoView extends StatelessWidget {
  const LabeledPhotoView({
    super.key,
    this.captureKey,
    required this.bytes,
    required this.imageSize,
    required this.objects,
    required this.selectedLemma,
    required this.onSelect,
    this.labeling = false,
    this.onVisibleObjects,
    this.showWatermark = true,
    this.emptyHint = '对准物体拍照，标注会叠在图上',
  });

  /// 只包住照片+标注内容，不含外层圆角裁剪，保存时才是直角图。
  final GlobalKey? captureKey;
  final Uint8List? bytes;
  final Size? imageSize;
  final List<VisionObject> objects;
  final String? selectedLemma;
  final ValueChanged<VisionObject> onSelect;
  final bool labeling;
  final ValueChanged<List<VisionObject>>? onVisibleObjects;
  final bool showWatermark;
  final String emptyHint;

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
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.photo_camera_outlined,
                        size: 40,
                        color: Color(0xFF94A3B8),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        emptyHint,
                        style: const TextStyle(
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
                    final fitted = fitContain(
                      imageSize ?? const Size(4, 3),
                      box,
                    );
                    final layouts = labeling
                        ? const <CalloutLayout>[]
                        : resolveLayouts(objects, fitted);
                    if (!labeling && onVisibleObjects != null) {
                      final visible =
                          layouts.map((l) => l.object).toList(growable: false);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        onVisibleObjects!(visible);
                      });
                    }
                    return Stack(
                      children: [
                        Positioned.fromRect(
                          rect: fitted,
                          child: RepaintBoundary(
                            key: captureKey,
                            child: SizedBox(
                              width: fitted.width,
                              height: fitted.height,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(
                                    child: Image.memory(
                                      bytes!,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                    ),
                                  ),
                                  if (labeling)
                                    const ColoredBox(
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
                                  if (!labeling)
                                    for (final layout in layouts)
                                      Positioned(
                                        left: layout.labelRect.left -
                                            fitted.left,
                                        top: layout.labelRect.top -
                                            fitted.top,
                                        child: CalloutCard(
                                          object: layout.object,
                                          selected: layout.object.lemma ==
                                              selectedLemma,
                                          onTap: () =>
                                              onSelect(layout.object),
                                        ),
                                      ),
                                  if (showWatermark && !labeling)
                                    const Positioned(
                                      right: 10,
                                      bottom: 10,
                                      child: PhotoWatermark(),
                                    ),
                                ],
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

  static Rect fitContain(Size image, Size box) {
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

  static const _labelGap = 6.0;

  /// 标签贴着物体；附近摆不开（会挡已有标签）的直接不显示。
  static List<CalloutLayout> resolveLayouts(
    List<VisionObject> objects,
    Rect imageRect,
  ) {
    final pending = <({VisionObject object, Offset target, Size size})>[];
    for (var i = 0; i < objects.length; i++) {
      final o = objects[i];
      pending.add((
        object: o,
        target: targetPoint(o, i, imageRect),
        size: estimateLabelSize(o),
      ));
    }

    final maxDist = (imageRect.shortestSide * 0.14).clamp(40.0, 96.0);

    final placed = <CalloutLayout>[];
    for (var i = 0; i < pending.length; i++) {
      final item = pending[i];
      final origin = findClearNearOrigin(
        target: item.target,
        size: item.size,
        bounds: imageRect,
        occupied: placed,
        index: i,
        maxDist: maxDist,
      );
      if (origin == null) continue;
      placed.add(
        CalloutLayout(
          object: item.object,
          target: item.target,
          labelRect: origin & item.size,
        ),
      );
    }
    return placed;
  }

  static Offset targetPoint(VisionObject o, int index, Rect imageRect) {
    if (o.bbox != null) {
      final b = o.bbox!;
      return Offset(
        imageRect.left + b.cx * imageRect.width,
        imageRect.top + (b.y1 * 0.35 + b.y2 * 0.65) * imageRect.height,
      );
    }
    final col = index % 3;
    final row = index ~/ 3;
    return Offset(
      imageRect.left + imageRect.width * (0.25 + col * 0.25),
      imageRect.top + imageRect.height * (0.3 + row * 0.2),
    );
  }

  static Size estimateLabelSize(VisionObject o) {
    const enStyle = TextStyle(
      fontSize: 9,
      fontWeight: FontWeight.w700,
      height: 1.1,
    );
    const zhStyle = TextStyle(
      fontSize: 8,
      fontWeight: FontWeight.w500,
      height: 1.1,
    );
    final en = TextPainter(
      text: TextSpan(text: o.en, style: enStyle),
      textDirection: TextDirection.ltr,
      maxLines: null,
    )..layout(maxWidth: 140);
    final zh = TextPainter(
      text: TextSpan(text: o.zh, style: zhStyle),
      textDirection: TextDirection.ltr,
      maxLines: null,
    )..layout(maxWidth: 140);
    final w = (en.width > zh.width ? en.width : zh.width) + 10;
    final h = en.height + zh.height + 8;
    en.dispose();
    zh.dispose();
    return Size(w.clamp(44.0, 150.0), h.clamp(24.0, 56.0));
  }

  static Offset clampOrigin(Offset o, Size size, Rect bounds) {
    final maxLeft = bounds.right - size.width - 4;
    final maxTop = bounds.bottom - size.height - 4;
    final left = maxLeft <= bounds.left + 4
        ? bounds.left + 4
        : o.dx.clamp(bounds.left + 4, maxLeft);
    final top = maxTop <= bounds.top + 4
        ? bounds.top + 4
        : o.dy.clamp(bounds.top + 4, maxTop);
    return Offset(left.toDouble(), top.toDouble());
  }

  static bool overlapsAny(Rect candidate, List<CalloutLayout> occupied) {
    final padded = candidate.inflate(_labelGap / 2);
    for (final other in occupied) {
      if (padded.overlaps(other.labelRect.inflate(_labelGap / 2))) {
        return true;
      }
    }
    return false;
  }

  static List<Offset> nearCandidates({
    required Offset target,
    required Size size,
    required Rect bounds,
    required int index,
  }) {
    final hw = size.width / 2;
    final hh = size.height / 2;
    final raw = <Offset>[
      Offset(target.dx - hw, target.dy - hh),
      Offset(target.dx - hw, target.dy - size.height - 6),
      Offset(target.dx - hw, target.dy + 6),
      Offset(target.dx - size.width - 6, target.dy - hh),
      Offset(target.dx + 6, target.dy - hh),
      Offset(target.dx - hw - 28, target.dy - hh - 10),
      Offset(target.dx - hw + 28, target.dy - hh - 10),
      Offset(target.dx - hw - 28, target.dy - hh + 10),
      Offset(target.dx - hw + 28, target.dy - hh + 10),
      Offset(target.dx - hw - 44, target.dy - hh),
      Offset(target.dx - hw + 44, target.dy - hh),
      Offset(target.dx - hw, target.dy - hh - 22),
      Offset(target.dx - hw, target.dy - hh + 22),
    ];
    final start = index % raw.length;
    final rotated = [
      ...raw.sublist(start),
      ...raw.sublist(0, start),
    ];
    return [
      for (final o in rotated) clampOrigin(o, size, bounds),
    ];
  }

  static Offset? findClearNearOrigin({
    required Offset target,
    required Size size,
    required Rect bounds,
    required List<CalloutLayout> occupied,
    required int index,
    required double maxDist,
  }) {
    Offset? best;
    var bestDist = double.infinity;

    void consider(Offset origin) {
      final rect = origin & size;
      final dist = (rect.center - target).distance;
      if (dist > maxDist) return;
      if (overlapsAny(rect, occupied)) return;
      if (dist < bestDist) {
        bestDist = dist;
        best = origin;
      }
    }

    for (final origin in nearCandidates(
      target: target,
      size: size,
      bounds: bounds,
      index: index,
    )) {
      consider(origin);
    }

    if (best == null) {
      const step = 8.0;
      for (var dy = -maxDist; dy <= maxDist; dy += step) {
        for (var dx = -maxDist; dx <= maxDist; dx += step) {
          consider(
            clampOrigin(
              Offset(
                target.dx - size.width / 2 + dx,
                target.dy - size.height / 2 + dy,
              ),
              size,
              bounds,
            ),
          );
        }
      }
    }

    return best;
  }
}

class CalloutLayout {
  const CalloutLayout({
    required this.object,
    required this.target,
    required this.labelRect,
  });

  final VisionObject object;
  final Offset target;
  final Rect labelRect;
}

class PhotoWatermark extends StatelessWidget {
  const PhotoWatermark({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Text(
        '有戏单词app',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: Colors.white.withValues(alpha: 0.82),
          shadows: const [
            Shadow(
              color: Color(0x99000000),
              blurRadius: 6,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }
}

/// 白底标签：上英文下中文，完整显示；无外框、无引线。
class CalloutCard extends StatelessWidget {
  const CalloutCard({
    super.key,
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
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: selected ? 0.82 : 0.62),
          borderRadius: BorderRadius.circular(5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                object.en,
                textAlign: TextAlign.center,
                softWrap: true,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                  color: selected
                      ? const Color(0xFF3F7D00)
                      : const Color(0xFF0F172A),
                ),
              ),
              Text(
                object.zh,
                textAlign: TextAlign.center,
                softWrap: true,
                style: const TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w500,
                  height: 1.1,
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
