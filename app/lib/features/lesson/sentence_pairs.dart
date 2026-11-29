import 'package:app_starter/features/lesson/lesson_models.dart';

/// 中英一句一对：中文按。！？；英文按 token 上的 .!?
class ArticleSentencePair {
  const ArticleSentencePair({
    required this.zh,
    required this.enTokens,
    required this.charStart,
    required this.charEnd,
  });

  final String zh;
  final List<LessonToken> enTokens;

  /// 在整篇朗读字符流中的区间（用于进度高亮）。
  final int charStart;
  final int charEnd;

  String get enText {
    final buf = StringBuffer();
    for (var i = 0; i < enTokens.length; i++) {
      final t = enTokens[i];
      if (i > 0 && !_isPunct(t.surface)) buf.write(' ');
      buf.write(t.surface);
    }
    return buf.toString();
  }
}

bool _isPunct(String s) => RegExp(r"^[.,!?;:—\-']+$").hasMatch(s);

List<String> splitZhSentences(String plain) {
  final text = plain.replaceAll(RegExp(r'\s+'), '').trim();
  if (text.isEmpty) return const [];
  final out = <String>[];
  final re = RegExp(r'[^。！？]+[。！？]+|[^。！？]+$');
  for (final m in re.allMatches(text)) {
    final s = m.group(0)!.trim();
    if (s.isNotEmpty) out.add(s);
  }
  return out;
}

List<List<LessonToken>> splitEnTokenSentences(List<LessonToken> tokens) {
  if (tokens.isEmpty) return const [];
  final groups = <List<LessonToken>>[];
  var cur = <LessonToken>[];
  for (final t in tokens) {
    cur.add(t);
    if (RegExp(r'[.!?]$').hasMatch(t.surface)) {
      groups.add(cur);
      cur = [];
    }
  }
  if (cur.isNotEmpty) groups.add(cur);
  return groups;
}

/// 用空格拼 token，得到与 [ArticleSentencePair.charStart/End] 一致的朗读文本。
String joinTokensForSpeech(List<LessonToken> tokens) {
  final buf = StringBuffer();
  for (var i = 0; i < tokens.length; i++) {
    final t = tokens[i];
    if (i > 0 && !_isPunct(t.surface)) buf.write(' ');
    buf.write(t.surface);
  }
  return buf.toString().trim();
}

List<ArticleSentencePair> buildArticleSentencePairs({
  required String zhPlain,
  required List<LessonToken> enTokens,
}) {
  final zhList = splitZhSentences(zhPlain);
  final enGroups = splitEnTokenSentences(enTokens);
  if (zhList.isEmpty && enGroups.isEmpty) return const [];

  final n = zhList.length > enGroups.length ? zhList.length : enGroups.length;
  final pairs = <ArticleSentencePair>[];
  var cursor = 0;

  for (var i = 0; i < n; i++) {
    final zh = i < zhList.length ? zhList[i] : '';
    final group = i < enGroups.length ? enGroups[i] : const <LessonToken>[];
    final start = cursor;
    for (var j = 0; j < group.length; j++) {
      final t = group[j];
      if (j > 0 && !_isPunct(t.surface)) cursor += 1; // space
      cursor += t.surface.length;
    }
    pairs.add(
      ArticleSentencePair(
        zh: zh,
        enTokens: group,
        charStart: start,
        charEnd: cursor,
      ),
    );
  }
  return pairs;
}
