import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:app_starter/core/network/api_client.dart';
import 'package:app_starter/core/ui/app_buttons.dart';
import 'package:app_starter/core/ui/app_haptics.dart';
import 'package:app_starter/features/vision/vision_record_page.dart';
import 'package:app_starter/features/vision/vision_repository.dart';

/// 识物历史列表（从「我的」进入）。
class VisionHistoryPage extends StatefulWidget {
  const VisionHistoryPage({super.key});

  @override
  State<VisionHistoryPage> createState() => _VisionHistoryPageState();
}

class _VisionHistoryPageState extends State<VisionHistoryPage> {
  static const _bg = Color(0xFFF8FAFC);
  static const _text = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _meta = Color(0xFF94A3B8);
  static const _border = Color(0xFFE2E8F0);

  final _repo = VisionRepository();
  List<VisionRecordSummary> _items = const [];
  bool _loading = true;
  String? _error;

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
      final items = await _repo.listRecords();
      if (!mounted) return;
      setState(() {
        _items = items;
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

  String _formatTime(DateTime? at) {
    if (at == null) return '';
    final local = at.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  Future<void> _open(VisionRecordSummary item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VisionRecordPage(recordId: item.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 24, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: withHaptic(() => Navigator.of(context).pop()),
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 18,
                      color: _text,
                    ),
                  ),
                  const Expanded(
                    child: Text(
                      '识物记录',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: _text,
                        height: 34 / 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 12),
              child: Text(
                '拍过的物体都在这，点开可回看标注与场景英语。',
                style: TextStyle(fontSize: 14, color: _muted, height: 20 / 14),
              ),
            ),
            Expanded(
              child: _loading && _items.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _error != null && _items.isEmpty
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
                          child: _items.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: const [
                                    SizedBox(height: 120),
                                    Center(
                                      child: Text(
                                        '还没有识物记录\n去中间「识物」拍一张吧',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: _meta,
                                          height: 1.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.separated(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    24,
                                    4,
                                    24,
                                    24,
                                  ),
                                  itemCount: _items.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, i) {
                                    final item = _items[i];
                                    return _HistoryTile(
                                      item: item,
                                      timeLabel: _formatTime(item.createdAt),
                                      onTap: () => _open(item),
                                    );
                                  },
                                ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.item,
    required this.timeLabel,
    required this.onTap,
  });

  final VisionRecordSummary item;
  final String timeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: withHaptic(onTap),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _VisionHistoryPageState._border),
          ),
          child: Row(
            children: [
              _Thumb(recordId: item.id),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _VisionHistoryPageState._text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.objectCount} 个单词'
                      '${timeLabel.isEmpty ? '' : ' · $timeLabel'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: _VisionHistoryPageState._meta,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: _VisionHistoryPageState._meta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({required this.recordId});

  final int recordId;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  final _repo = VisionRepository();
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _repo.fetchRecordImage(widget.recordId);
      if (!mounted) return;
      setState(() => _bytes = Uint8List.fromList(raw));
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 64,
        height: 64,
        child: _bytes != null
            ? Image.memory(_bytes!, fit: BoxFit.cover)
            : ColoredBox(
                color: const Color(0xFFF1F5F9),
                child: Icon(
                  _failed
                      ? Icons.broken_image_outlined
                      : Icons.photo_outlined,
                  size: 22,
                  color: _VisionHistoryPageState._meta,
                ),
              ),
      ),
    );
  }
}
