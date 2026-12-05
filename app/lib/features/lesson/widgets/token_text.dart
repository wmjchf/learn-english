import 'package:flutter/material.dart';
import 'package:app_starter/core/ui/app_haptics.dart';
import 'package:app_starter/features/lesson/lemma_match.dart';
import 'package:app_starter/features/lesson/lesson_models.dart';

typedef TokenTap = void Function(LessonToken token);

/// 英文 token 流：目标词黄底；focus 词（生词本跳转）蓝底描边。
/// [revealUpTo] 非 null 时：字符起点 ≥ 该值的词灰度（朗读进度）。
class TokenText extends StatelessWidget {
  const TokenText({
    super.key,
    required this.tokens,
    required this.onTap,
    this.knownLemmas = const {},
    this.tempHighlightLemmas = const {},
    this.focusLemmas = const {},
    this.lemmaKeys,
    this.leading,
    this.fontSize = 16,
    this.revealUpTo,
    this.charOffset = 0,
  });

  final List<LessonToken> tokens;
  final TokenTap onTap;
  final Set<String> knownLemmas;
  final Set<String> tempHighlightLemmas;
  /// 从生词本点进原文时强调的词。
  final Set<String> focusLemmas;
  /// 过词定位：lemma → GlobalKey（每个 lemma 只绑第一次出现）。
  final Map<String, GlobalKey>? lemmaKeys;
  final Widget? leading;
  final double fontSize;
  /// 整篇已读到的字符位置；null = 全部正常显示。
  final int? revealUpTo;
  /// 本段 tokens 在整篇字符流中的起始偏移。
  final int charOffset;

  static const _text = Color(0xFF17202E);
  static const _dim = Color(0xFFB8C0CC);
  static const _hlBg = Color(0xFFFFF3C4);
  static const _hlFg = Color(0xFF8A5A00);
  static const _focusBg = Color(0xFFECFCCB);
  static const _focusFg = Color(0xFF4D7C0F);
  static const _focusBorder = Color(0xFF7AC70C);

  static bool _isPunct(String s) =>
      RegExp(r"^[.,!?;:—\-']+$").hasMatch(s);

  @override
  Widget build(BuildContext context) {
    final attachedKeys = <String>{};
    var cursor = charOffset;
    final starts = <int>[];
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (i > 0 && !_isPunct(t.surface)) cursor += 1;
      starts.add(cursor);
      cursor += t.surface.length;
    }

    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ?leading,
        ...List.generate(tokens.length, (i) {
          final t = tokens[i];
          final lemma = cleanLemma(t.lemma.isNotEmpty ? t.lemma : t.surface);
          final isPunct = _isPunct(t.surface);
          final showFocus =
              lemma.isNotEmpty && lemmaKnown(lemma, focusLemmas);
          final showTarget = t.isTarget &&
              !lemmaKnown(lemma, knownLemmas) &&
              lemma.isNotEmpty;
          final showTemp = lemmaKnown(lemma, tempHighlightLemmas);
          final highlight = showTarget || showTemp;
          final unread =
              revealUpTo != null && starts[i] >= revealUpTo!;

          final baseColor = showFocus
              ? _focusFg
              : (highlight ? _hlFg : _text);
          final color = unread ? _dim : baseColor;

          final child = Text(
            t.surface,
            style: TextStyle(
              fontSize: fontSize,
              height: 24 / fontSize,
              fontWeight: (highlight || showFocus) && !unread
                  ? FontWeight.w700
                  : FontWeight.w400,
              color: color,
              decoration: t.isReview && !highlight && !showFocus
                  ? TextDecoration.underline
                  : TextDecoration.none,
            ),
          );

          if (isPunct && t.lemma.length <= 1) {
            return child;
          }

          Widget painted = child;
          if (!unread && showFocus) {
            painted = Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              decoration: BoxDecoration(
                color: _focusBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: _focusBorder, width: 1.2),
              ),
              child: child,
            );
          } else if (!unread && highlight) {
            painted = Container(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: _hlBg,
                borderRadius: BorderRadius.circular(3),
              ),
              child: child,
            );
          }

          Widget tap = GestureDetector(
            onTap: withHaptic(() => onTap(t)),
            behavior: HitTestBehavior.opaque,
            child: painted,
          );

          final gKey = lemmaKeys?[lemma];
          if (gKey != null && lemma.isNotEmpty && attachedKeys.add(lemma)) {
            tap = KeyedSubtree(key: gKey, child: tap);
          }
          return tap;
        }),
      ],
    );
  }
}
