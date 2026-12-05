/// 与后端 `lessonTokenize.isTargetLemma` 同口径。
String cleanLemma(String raw) =>
    raw.trim().toLowerCase().replaceAll(RegExp(r"[^a-z'-]"), '');

bool matchesTargetLemma(String lemma, Set<String> targetSet) {
  if (lemma.isEmpty) return false;
  if (targetSet.contains(lemma)) return true;
  for (final t in targetSet) {
    if (t.isEmpty) continue;
    if (lemma == '${t}s' || lemma == '${t}ed' || lemma == '${t}ing') {
      return true;
    }
    if (t.endsWith('e') && lemma == '${t.substring(0, t.length - 1)}ing') {
      return true;
    }
    if (lemma.startsWith(t) && lemma.length - t.length <= 3) return true;
  }
  return false;
}

/// 屈折形归到目标词表原形。
String canonicalTargetLemma(String lemma, Iterable<String> targets) {
  final cleanedTargets = [
    for (final raw in targets) cleanLemma(raw),
  ].where((e) => e.isNotEmpty);
  if (cleanedTargets.contains(lemma)) return lemma;
  for (final t in cleanedTargets) {
    if (lemma == '${t}s' || lemma == '${t}ed' || lemma == '${t}ing') return t;
    if (t.endsWith('e') && lemma == '${t.substring(0, t.length - 1)}ing') {
      return t;
    }
    if (lemma.startsWith(t) && lemma.length - t.length <= 3) return t;
  }
  return lemma;
}

Set<String> targetLemmaSet(Iterable<String> targets) => {
      for (final raw in targets) cleanLemma(raw),
    }..removeWhere((e) => e.isEmpty);

/// 已知原形时，文中屈折形也应视为已认识。
bool lemmaKnown(String tokenLemma, Set<String> knownLemmas) {
  final lemma = cleanLemma(tokenLemma);
  if (lemma.isEmpty) return false;
  if (knownLemmas.contains(lemma)) return true;
  return matchesTargetLemma(lemma, knownLemmas);
}
