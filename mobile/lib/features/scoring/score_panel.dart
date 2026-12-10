import 'package:flutter/material.dart';

import '../../app/nexo_components.dart';
import '../../core/api/api_client.dart';
import '../leaderboard/leaderboard_page.dart';

class ScorePanel extends StatefulWidget {
  const ScorePanel(
      {required this.sessionId,
      required this.teamId,
      this.api,
      this.refreshRevision = 0,
      super.key});
  final String sessionId;
  final String teamId;
  final ApiClient? api;
  final int refreshRevision;
  @override
  State<ScorePanel> createState() => _ScorePanelState();
}

class _ScorePanelState extends State<ScorePanel> {
  late final ApiClient api = widget.api ?? ApiClient();
  Map<String, dynamic>? value;
  Object? failure;
  bool loading = false;
  bool reloadRequested = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ScorePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId ||
        oldWidget.teamId != widget.teamId ||
        oldWidget.refreshRevision != widget.refreshRevision) {
      _load();
    }
  }

  Future<void> _load() async {
    if (loading) {
      reloadRequested = true;
      return;
    }
    loading = true;
    if (value == null && mounted) setState(() {});
    do {
      reloadRequested = false;
      try {
        final next = await api.get(
            '/game-sessions/${widget.sessionId}/teams/${widget.teamId}/score');
        if (mounted) {
          final changed = value == null ||
              value!['score'] != next['score'] ||
              value!['hints_used'] != next['hints_used'] ||
              value!['effective_elapsed_seconds'] !=
                  next['effective_elapsed_seconds'] ||
              value!['finished_at'] != next['finished_at'];
          if (changed || failure != null) {
            setState(() {
              value = next;
              failure = null;
            });
          }
        }
      } catch (error) {
        if (mounted && value == null) setState(() => failure = error);
      }
    } while (mounted && reloadRequested);
    loading = false;
    if (mounted && value == null) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (value == null && loading) {
      return const Card(
          child: Padding(
              padding: EdgeInsets.all(20),
              child: Row(children: [
                SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 12),
                Text('در حال دریافت امتیاز از سرور…'),
              ])));
    }
    if (value == null && failure != null) {
      return NexoErrorView(
          message: ApiClient.isNetworkFailure(failure!)
              ? 'دریافت امتیاز ممکن نشد. اتصال را بررسی و دوباره تلاش کنید.'
              : 'امتیاز فعلاً در دسترس نیست. دوباره تلاش کنید.',
          offline: ApiClient.isNetworkFailure(failure!),
          onRetry: _load);
    }
    if (value == null) {
      return const SizedBox.shrink();
    }
    final current = value!;
    return Card(
        child: ListTile(
      leading: const Icon(Icons.stars),
      title: Text('امتیاز تیم: ${current['score'] ?? 0}'),
      subtitle: Text(
          'راهنما: ${current['hints_used'] ?? 0}  |  زمان مؤثر: ${current['effective_elapsed_seconds'] ?? 0} ثانیه'),
      trailing: IconButton(
        tooltip: 'رتبه‌بندی',
        icon: const Icon(Icons.emoji_events),
        onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => LeaderboardPage(
                    sessionId: widget.sessionId, api: widget.api))),
      ),
    ));
  }
}
