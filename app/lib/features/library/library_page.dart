import 'package:flutter/material.dart';
import 'package:app_starter/core/network/api_client.dart';
import 'package:app_starter/core/theme/app_colors.dart';
import 'package:app_starter/core/ui/app_toast.dart';
import 'package:app_starter/features/library/library_models.dart';
import 'package:app_starter/features/library/library_repository.dart';
import 'package:app_starter/features/lesson/lesson_article_page.dart';
import 'package:app_starter/features/lesson/lesson_repository.dart';
import 'package:app_starter/features/shell/app_navigator.dart';
import 'package:app_starter/core/ui/app_buttons.dart';
import 'package:app_starter/core/ui/app_haptics.dart';

/// 文章库 Tab：对齐 Figma Phone/文章库。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _repo = LibraryRepository();
  final _lessonRepo = LessonRepository();

  String _filter = 'all';
  LibraryPayload? _data;
  bool _loading = true;
  bool _generating = false;
  String? _error;

  static const _bg = Color(0xFFF8FAFC);
  static const _text = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _meta = Color(0xFF94A3B8);
  static const _blue = Color(0xFF7AC70C);
  static const _border = Color(0xFFE2E8F0);
  static const _chipBg = Color(0xFFF7FEE7);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.list(status: _filter);
      if (!mounted) return;
      setState(() {
        _data = data;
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

  Future<void> _setFilter(String status) async {
    if (_filter == status) return;
    setState(() => _filter = status);
    await _load();
  }

  Future<void> _openLesson(int id) async {
    try {
      final lesson = await _lessonRepo.getById(id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LessonArticlePage(lesson: lesson),
        ),
      );
      if (mounted) _load();
    } catch (_) {
      /* 静默失败 */
    }
  }

  void _toast(String message, {String? actionLabel, VoidCallback? onAction}) {
    final ctx = AppNavigator.key.currentContext ?? context;
    AppToast.show(
      ctx,
      message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  Future<void> _generate() async {
    if (_generating) return;
    final quota = _data?.quota;
    if (quota != null && !quota.canGenerateFree) {
      _toast(quota.hint);
      return;
    }

    setState(() => _generating = true);
    try {
      // 后台生成：不挡操作，顶栏徽章提示；完成后 toast
      final result = await _repo.generate();
      if (!mounted) return;
      setState(() {
        _generating = false;
        _filter = 'all';
      });
      await _load();
      if (!mounted) return;
      final lesson = result.lesson;
      _toast(
        '已生成完成',
        actionLabel: '去看',
        onAction: () {
          final nav = AppNavigator.key.currentState;
          if (nav == null) return;
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => LessonArticlePage(lesson: lesson),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      _toast(e is ApiException ? e.message : '生成失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: _loading && _data == null
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : _error != null && _data == null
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
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (Navigator.of(context).canPop()) ...[
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 36,
                                  minHeight: 36,
                                ),
                                onPressed: withHaptic(
                                  () => Navigator.of(context).pop(),
                                ),
                                icon: const Icon(
                                  Icons.arrow_back_ios_new_rounded,
                                  size: 18,
                                  color: _text,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            const Expanded(
                              child: Text(
                                '文章库',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  color: _text,
                                  height: 34 / 28,
                                ),
                              ),
                            ),
                            if (_generating) ...[
                              const SizedBox(width: 12),
                              const _GeneratingBadge(),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '读过的都在这。想换一篇，再生成一次。',
                          style: TextStyle(
                            fontSize: 14,
                            color: _muted,
                            height: 20 / 14,
                          ),
                        ),
                        const SizedBox(height: 20),
                        _GenerateHero(
                          hint: _generating
                              ? '正在后台生成，可先去别处逛逛…'
                              : (_data?.quota.hint ??
                                  '今天还可免费生成 1 次'),
                          generating: _generating,
                          canGenerate:
                              _data?.quota.canGenerateFree ?? true,
                          onGenerate: _generate,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            _FilterChip(
                              label: '全部',
                              selected: _filter == 'all',
                              onTap: () => _setFilter('all'),
                            ),
                            const SizedBox(width: 8),
                            _FilterChip(
                              label: '未读',
                              selected: _filter == 'unread',
                              onTap: () => _setFilter('unread'),
                            ),
                            const SizedBox(width: 8),
                            _FilterChip(
                              label: '已读',
                              selected: _filter == 'done',
                              onTap: () => _setFilter('done'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if ((_data?.items ?? []).isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Text(
                              '还没有文章。去今日读一篇，或点上方生成。',
                              style: TextStyle(fontSize: 13, color: _meta),
                            ),
                          )
                        else
                          ..._data!.items.map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _LessonRow(
                                item: item,
                                onTap: () => _openLesson(item.id),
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

class _GenerateHero extends StatelessWidget {
  const _GenerateHero({
    required this.hint,
    required this.generating,
    required this.canGenerate,
    required this.onGenerate,
  });

  final String hint;
  final bool generating;
  final bool canGenerate;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final enabled = !generating && canGenerate;
    final label = generating
        ? '生成中…'
        : (canGenerate ? '生成新文章' : '今日免费已用完');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '手动再生成',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.92),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '自动篇不够学，或不满意？',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 28 / 20,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            hint,
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.88),
              height: 18 / 13,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: AppFilledButton(
              onPressed: enabled ? onGenerate : null,
              style: AppFilledButton.styleFrom(
                backgroundColor: Colors.white,
                disabledBackgroundColor: Colors.white.withValues(alpha: 0.55),
                foregroundColor: AppColors.accent,
                disabledForegroundColor:
                    AppColors.accent.withValues(alpha: 0.45),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: withHaptic(onTap),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? _LibraryPageState._chipBg : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected
                ? _LibraryPageState._blue
                : _LibraryPageState._border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: selected
                ? _LibraryPageState._blue
                : _LibraryPageState._muted,
          ),
        ),
      ),
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.item, required this.onTap});

  final LibraryLessonCard item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = !item.isDone;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: withHaptic(onTap),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 100,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _LibraryPageState._border),
          ),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 40,
                decoration: BoxDecoration(
                  color: unread
                      ? _LibraryPageState._blue
                      : _LibraryPageState._border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: unread
                            ? _LibraryPageState._blue
                            : _LibraryPageState._meta,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.theme.isNotEmpty ? item.theme : item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _LibraryPageState._text,
                        height: 22 / 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.metaLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: _LibraryPageState._meta,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 标题右侧非阻断提示：生成中可继续操作其它 Tab / 列表。
class _GeneratingBadge extends StatelessWidget {
  const _GeneratingBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primaryBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
          SizedBox(width: 8),
          Text(
            '生成中…',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _LibraryPageState._text,
            ),
          ),
        ],
      ),
    );
  }
}
