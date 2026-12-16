import 'package:flutter/material.dart';
import 'package:app_starter/core/network/api_client.dart';
import 'package:app_starter/core/theme/app_colors.dart';
import 'package:app_starter/core/ui/app_toast.dart';
import 'package:app_starter/features/auth/auth_repository.dart';
import 'package:app_starter/features/onboarding/bank_models.dart';
import 'package:app_starter/features/onboarding/bank_repository.dart';
import 'package:app_starter/features/onboarding/guide_page.dart';
import 'package:app_starter/features/onboarding/plan_repository.dart';
import 'package:app_starter/features/onboarding/self_assess_page.dart';
import 'package:app_starter/features/library/library_page.dart';
import 'package:app_starter/features/profile/edit_profile_page.dart';
import 'package:app_starter/features/profile/me_models.dart';
import 'package:app_starter/features/profile/me_repository.dart';
import 'package:app_starter/features/profile/plan_edit_sheets.dart';
import 'package:app_starter/features/vision/vision_history_page.dart';
import 'package:app_starter/features/vocab/vocab_page.dart';
import 'package:app_starter/core/ui/app_buttons.dart';
import 'package:app_starter/core/ui/app_haptics.dart';

/// 我的 Tab：对齐 Figma Phone/我的。
class MePage extends StatefulWidget {
  const MePage({super.key});

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  final _repo = MeRepository();
  final _auth = AuthRepository();
  final _banks = BankRepository();
  final _plans = PlanRepository();

  MeSummary? _me;
  List<WordBank> _bankList = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  static const _bg = Color(0xFFF8FAFC);
  static const _text = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _meta = Color(0xFF94A3B8);
  static const _blue = Color(0xFF7AC70C);
  static const _border = Color(0xFFE2E8F0);
  static const _divider = Color(0xFFF1F5F9);
  static const _minuteOptions = [10, 15, 20, 30, 45, 60];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _planLine {
    final m = _me?.profile?.dailyMinutes;
    final d = _me?.profile?.targetDays;
    if (m == null) return '未设置';
    if (d == null) return '$m 分钟';
    return '$m 分钟 · 约 $d 天';
  }

  String get _bankTitle {
    final id = _me?.profile?.primaryBankId;
    if (id != null) {
      for (final b in _bankList) {
        if (b.id == id) return b.title;
      }
    }
    final heroTitle = _me?.hero.bankTitle ?? '';
    return heroTitle.isEmpty ? '未选词库' : heroTitle;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.fetch(),
        _banks.list(),
      ]);
      if (!mounted) return;
      setState(() {
        _me = results[0] as MeSummary;
        _bankList = results[1] as List<WordBank>;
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

  Future<void> _editDaily() async {
    final profile = _me?.profile;
    if (profile == null || _busy) return;
    final result = await showModalBottomSheet<DailyPick>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x66000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DailyPickerSheet(
        minutes: profile.dailyMinutes ?? 20,
        days: profile.targetDays ?? 1,
        options: _minuteOptions,
        estimate: (minutes) => _plans.estimate(minutes: minutes),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _plans.confirm(minutes: result.minutes, days: result.days);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      AppToast.show(context, '计划已更新');
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, e is ApiException ? e.message : '更新失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editBank() async {
    if (_bankList.isEmpty || _busy) return;
    final picked = await showModalBottomSheet<WordBank>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x66000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => BankPickerSheet(
        items: _bankList,
        selectedId: _me?.profile?.primaryBankId,
      ),
    );
    if (picked == null || !mounted) return;
    if (picked.id == _me?.profile?.primaryBankId) return;

    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierColor: const Color(0x66000000),
      builder: (ctx) => AlertDialog(
        title: Text('切换到「${picked.title}」？'),
        content: const Text('切换后会重算预估天数；已学进度按词保留，不按旧计划天数回溯。'),
        actions: [
          AppTextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          AppFilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认切换'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final res = await _banks.switchBank(picked.id);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      AppToast.show(context, '已切换到 ${res.bank.title}');
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, e is ApiException ? e.message : '切换失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editProfile() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EditProfilePage(hero: _me?.hero),
      ),
    );
    if (changed == true && mounted) _load();
  }

  void _openLibrary() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const LibraryPage()),
    );
  }

  void _openVocab() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const VocabPage()),
    );
  }

  void _openVisionHistory() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const VisionHistoryPage()),
    );
  }

  void _reassess() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SelfAssessPage(reassess: true),
      ),
    );
  }

  void _remind() {
    AppToast.show(context, '学习提醒即将接入');
  }

  Future<void> _account() async {
    final phone = _me?.user.phone ?? '';
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x66000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '账号',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: _text,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  phone.isEmpty ? '已登录' : phone,
                  style: const TextStyle(fontSize: 15, color: _muted),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 48,
                  child: AppOutlinedButton(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await _logout();
                    },
                    style: AppOutlinedButton.styleFrom(
                      foregroundColor: _blue,
                      side: const BorderSide(color: _border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '退出登录',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                AppTextButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _confirmDeleteAccount();
                  },
                  child: const Text(
                    '注销账号',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('注销账号？'),
          content: const Text(
            '将永久删除账号、学习画像、日课、生词与登录信息，且无法恢复。同一手机号之后可重新注册。\n\n若仅换设备，请选择「退出登录」。',
          ),
          actions: [
            AppTextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            AppTextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: AppTextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
              child: const Text('注销'),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    try {
      await _auth.deleteAccount();
      if (!mounted) return;
      AppToast.show(context, '账号已注销');
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const GuidePage()),
        (_) => false,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '注销失败，请稍后重试');
    }
  }

  Future<void> _logout() async {
    await _auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const GuidePage()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: _loading && _me == null
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : _error != null && _me == null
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
                        const Text(
                          '我的',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: _text,
                            height: 34 / 28,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _HeroCard(
                          hero: _me!.hero,
                          onEdit: _editProfile,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _StatCard(
                                label: '词汇量',
                                value: _me!.stats.vocabLabel,
                                footnote: _me!.stats.weekDeltaLabel,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatCard(
                                label: '连胜',
                                value: _me!.stats.streakLabel,
                                footnote: _me!.stats.streakFootnote,
                                accent: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          '学习',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _meta,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _border),
                          ),
                          child: Column(
                            children: [
                              _SettingRow(
                                title: '文章库',
                                subtitle: '读过的短文都在这',
                                onTap: _openLibrary,
                              ),
                              const Divider(height: 1, color: _divider),
                              _SettingRow(
                                title: '生词本',
                                subtitle: '到期复习与闪卡',
                                onTap: _openVocab,
                              ),
                              const Divider(height: 1, color: _divider),
                              _SettingRow(
                                title: '识物记录',
                                subtitle: '拍过的物体与场景英语',
                                onTap: _openVisionHistory,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          '计划',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _meta,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _border),
                          ),
                          child: Column(
                            children: [
                              _SettingRow(
                                title: '每日时间',
                                subtitle: _planLine,
                                onTap: _busy ? null : _editDaily,
                              ),
                              const Divider(height: 1, color: _divider),
                              _SettingRow(
                                title: '主词库',
                                subtitle: _bankTitle,
                                onTap: _busy ? null : _editBank,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _border),
                          ),
                          child: Column(
                            children: [
                              _SettingRow(
                                title: '重新 AI 测评',
                                subtitle: '只更新能力水平，不改文章难度基准',
                                onTap: _reassess,
                              ),
                              const Divider(height: 1, color: _divider),
                              _SettingRow(
                                title: '学习提醒',
                                subtitle: '每日推送时间',
                                onTap: _remind,
                              ),
                              const Divider(height: 1, color: _divider),
                              _SettingRow(
                                title: '账号',
                                subtitle: _me!.user.phone.isEmpty
                                    ? '手机号 · 注销'
                                    : '${_me!.user.phone} · 注销',
                                onTap: _account,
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

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.hero, required this.onEdit});

  final MeHero hero;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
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
            '学习画像',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.92),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hero.title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 32 / 24,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hero.abilityLine,
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.88),
              height: 20 / 13,
            ),
          ),
          Text(
            hero.note,
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.88),
              height: 20 / 13,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: AppFilledButton(
              onPressed: onEdit,
              style: AppFilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: const Text(
                '编辑画像',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.footnote,
    this.accent = false,
  });

  final String label;
  final String value;
  final String footnote;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      decoration: BoxDecoration(
        color: accent ? AppColors.accentSoft : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent ? AppColors.accentBorder : _MePageState._border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: accent ? AppColors.accentDeep : _MePageState._meta,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: accent ? AppColors.accent : _MePageState._text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            footnote,
            style: TextStyle(
              fontSize: 11,
              color: accent ? AppColors.accentDeep : _MePageState._muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap == null ? null : withHaptic(onTap!),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: _MePageState._text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: _MePageState._meta,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right,
              size: 20,
              color: _MePageState._meta,
            ),
          ],
        ),
      ),
    );
  }
}
