import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../app/nexo_components.dart';
import '../../app/nexo_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/errors/api_error.dart';
import '../../core/offline/offline_sync_service.dart';
import '../../core/offline/sync_state.dart';
import '../scoring/score_panel.dart';
import '../hints/hints_panel.dart';
import 'node_renderer.dart';
import 'runtime_repository.dart';
import 'server_timer.dart';

class GameplayPage extends StatefulWidget {
  const GameplayPage(
      {required this.sessionId,
      this.gameName = 'بازی فعال',
      this.teamName,
      this.repository,
      this.syncService,
      this.api,
      super.key});
  final String sessionId;
  final String gameName;
  final String? teamName;
  final RuntimeRepository? repository;
  final OfflineSyncService? syncService;
  final ApiClient? api;

  @override
  State<GameplayPage> createState() => _GameplayPageState();
}

class _GameplayPageState extends State<GameplayPage>
    with WidgetsBindingObserver {
  late final RuntimeRepository repository;
  late final OfflineSyncService sync;
  Map<String, dynamic>? runtime;
  String? error;
  String? selectedNodeId;
  bool sending = false;
  bool refreshing = false;
  bool reconnecting = false;
  bool foreground = true;
  int scoreRefreshRevision = 0;
  final Map<String, String> operationKeys = {};
  Timer? poll;

  @override
  void initState() {
    super.initState();
    repository = widget.repository ?? RuntimeRepository(widget.api);
    sync = widget.syncService ?? OfflineSyncService();
    WidgetsBinding.instance.addObserver(this);
    refresh();
    _startPolling();
  }

  @override
  void dispose() {
    poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) {
      _startPolling();
      reconnect();
    } else {
      poll?.cancel();
      poll = null;
    }
  }

  void _startPolling() {
    poll?.cancel();
    if (!foreground || !mounted) return;
    poll = Timer.periodic(const Duration(seconds: 5), (_) => reconnect());
  }

  Future<void> refresh({bool refreshScore = false}) async {
    if (refreshing || !mounted) return;
    refreshing = true;
    try {
      final next = await repository.projection(widget.sessionId);
      if (!mounted) return;
      setState(() {
        runtime = next;
        error = null;
        if (refreshScore) scoreRefreshRevision++;
      });
      if (next['_cached'] == true) {
        sync.status.setState(SyncState.offline);
      }
    } catch (failure) {
      if (mounted) {
        setState(() => error = _gameStatusFailure(failure));
      }
    } finally {
      refreshing = false;
    }
  }

  Future<void> reconnect() async {
    if (!mounted || !foreground || reconnecting || sending || refreshing) {
      return;
    }
    reconnecting = true;
    try {
      await refresh();
      if (runtime == null || runtime!['_cached'] == true) return;
      await sync.sync();
      await refresh(refreshScore: true);
    } catch (_) {
      if (mounted) {
        sync.status.setState(SyncState.syncError, message: 'REFRESH_REQUIRED');
      }
    } finally {
      reconnecting = false;
    }
  }

  Future<void> submit(
      Map<String, dynamic> evidence, Map<String, dynamic> node) async {
    if (sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final id = node['id'] as String;
      final operationKey = '$id:${jsonEncode(evidence)}';
      final key = operationKeys.putIfAbsent(operationKey, const Uuid().v4);
      if (node['status'] == 'AVAILABLE') {
        final startKey =
            operationKeys.putIfAbsent('$id:start', const Uuid().v4);
        await repository.start(id, key: startKey);
        operationKeys.remove('$id:start');
      }
      final config = node['config'] as Map<String, dynamic>? ?? {};
      final result = await repository.submitWithOfflineFallback(
          sessionId: widget.sessionId,
          nodeId: id,
          evidence: evidence,
          nodeType: node['node_type'] as String,
          delayedValidationAllowed:
              config['offline_submission_allowed'] == true,
          teamId: runtime?['team_id'] as String?,
          idempotencyKey: key);
      operationKeys.remove(operationKey);
      if (!mounted) return;
      if (result['pending_verification'] == true) {
        sync.status.setState(SyncState.actionPending);
        return;
      }
      await refresh(refreshScore: true);
      if (result['accepted'] == false) {
        throw const ApiError(code: 'ANSWER_REJECTED', message: '');
      }
      if (mounted &&
          node['node_type'] == 'Multiple Choice' &&
          result['accepted'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('پاسخ شما تأیید شد.')),
        );
      }
    } catch (failure) {
      final safe = failure is ApiError
          ? failure
          : const ApiError(code: 'NETWORK_UNAVAILABLE', message: '');
      if (mounted) setState(() => error = safe.userMessage);
      if (failure is! ApiError || !ApiClient.isNetworkFailure(failure)) {
        operationKeys.remove('${node['id']}:${jsonEncode(evidence)}');
      }
      throw safe;
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = runtime;
    final nodes =
        (data?['nodes'] as List?)?.whereType<Map<String, dynamic>>().toList() ??
            [];
    final active = (data?['active_node_ids'] as List?) ?? [];
    final availableNodes =
        nodes.where((node) => active.contains(node['id'])).toList();
    final node = availableNodes
            .where((node) => node['id'] == selectedNodeId)
            .firstOrNull ??
        availableNodes.firstOrNull;
    final complete = data?['status'] == 'COMPLETED';
    final sessionStatus = data?['session_status'] as String?;
    final paused = sessionStatus == 'PAUSED' || data?['status'] == 'PAUSED';
    final sessionFinished = sessionStatus == 'FINISHED';
    final sessionCancelled = sessionStatus == 'CANCELLED';
    final title = complete
        ? 'مأموریت کامل شد'
        : sessionFinished
            ? 'بازی پایان یافت'
            : sessionCancelled
                ? 'بازی لغو شد'
                : node?['title'] as String? ?? 'در انتظار مأموریت';
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.gameName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'تازه‌سازی وضعیت بازی',
            onPressed: reconnect,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: NexoPageBody(
        child: data == null
            ? error == null
                ? const NexoLoading(message: 'در حال دریافت مأموریت…')
                : NexoErrorView(message: error!, onRetry: refresh)
            : AnimatedBuilder(
                animation: sync.status,
                builder: (context, _) => RefreshIndicator(
                  onRefresh: reconnect,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (sync.status.userMessage case final message?)
                        NexoNotice(message),
                      if (error case final message?)
                        NexoNotice(message,
                            icon: Icons.error_outline, color: NexoTheme.danger),
                      if (paused)
                        const NexoNotice(
                            'مدیر بازی موقتاً بازی را متوقف کرده است.',
                            icon: Icons.pause_circle_outline),
                      if (availableNodes.length > 1 &&
                          !complete && !sessionFinished && !sessionCancelled)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final available in availableNodes)
                                ChoiceChip(
                                  label: Text(available['title'] as String? ??
                                      'مأموریت'),
                                  selected: available['id'] == node?['id'],
                                  onSelected: sending
                                      ? null
                                      : (_) => setState(() {
                                            selectedNodeId =
                                                available['id'] as String;
                                          }),
                                ),
                            ],
                          ),
                        ),
                      NexoCityHeader(
                        eyebrow: widget.teamName ?? 'مأموریت تیم',
                        title: title,
                        body: complete
                            ? 'تیم شما به پایان مسیر رسید.'
                            : sessionFinished || sessionCancelled
                                ? null
                                : node == null
                                    ? 'این صفحه با باز شدن مأموریت به‌روز می‌شود.'
                                    : _missionGuidance(node),
                      ),
                      if (!complete && !sessionFinished && !sessionCancelled &&
                          node != null) ...[
                        for (final message in (data['private_messages']
                                as List? ?? const []).whereType<Map>())
                          if (message['text'] case final String text)
                            NexoNotice(text, icon: Icons.mail_outline),
                        AbsorbPointer(
                          absorbing: sending || paused,
                          child: NodeRenderer(
                            key: ValueKey(node['id']),
                            node: node,
                            sessionId: widget.sessionId,
                            onEvidenceChanged: refresh,
                            onSubmit: (evidence) => submit(evidence, node),
                          ),
                        ),
                        if (sending)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: LinearProgressIndicator(),
                          ),
                        HintsPanel(
                          key: ValueKey('hints-${node['id']}'),
                          nodeId: node['id'] as String,
                          enabled: !paused,
                          api: widget.api,
                        ),
                      ],
                      ServerTimer(runtime: data),
                      ScorePanel(
                        sessionId: widget.sessionId,
                        teamId: data['team_id'] as String? ?? '',
                        api: widget.api,
                        refreshRevision: scoreRefreshRevision,
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

String? _missionGuidance(Map<String, dynamic> node) {
  final config = node['config'] as Map? ?? const {};
  final guidance = config['guidance_text'];
  if (guidance is String && guidance.trim().isNotEmpty) return guidance;
  if (!['QR', 'GPS / Location', 'Checkpoint'].contains(node['node_type'])) {
    return null;
  }
  for (final key in ['instruction', 'prompt', 'description']) {
    final value = config[key];
    if (value is String && value.trim().isNotEmpty) return value;
  }
  return node['node_type'] == 'QR'
      ? 'کد مربوط به این مأموریت را پیدا کنید و با دوربین اسکن کنید.'
      : 'وقتی به مقصد رسیدید، موقعیت گوشی را بررسی کنید.';
}

String _gameStatusFailure(Object failure) {
  if (failure is ApiError) {
    final statusCode = failure.statusCode;
    if (statusCode != null) {
      return switch (statusCode) {
        401 => 'نشست ورود شما پایان یافته است. دوباره وارد حساب شوید.',
        403 => 'این دستگاه اجازه مشاهده وضعیت این بازی را ندارد.',
        404 => 'نشست بازی پیدا نشد یا دیگر در دسترس نیست.',
        422 => 'وضعیت نشست برای این بازیکن معتبر نیست. صفحه را تازه کنید.',
        >= 500 => 'سرور موقتاً پاسخ‌گو نیست. کمی بعد دوباره تلاش کنید.',
        _ when failure.code == 'INVALID_RESPONSE' =>
          'پاسخ وضعیت بازی از سرور معتبر نبود. دوباره تلاش کنید.',
        _ => 'دریافت وضعیت بازی انجام نشد. دوباره تلاش کنید.',
      };
    }
    if (failure.code == 'INVALID_RESPONSE') {
      return 'پاسخ وضعیت بازی از سرور معتبر نبود. دوباره تلاش کنید.';
    }
  }
  return switch (ApiClient.diagnosticFailureKind(failure)) {
    'timeout' => 'پاسخ سرور دیر رسید. اتصال را بررسی و دوباره تلاش کنید.',
    'tls' =>
      'اتصال امن به سرور برقرار نشد. تاریخ و اینترنت گوشی را بررسی کنید.',
    'socket' => 'سرور در دسترس نیست. اینترنت گوشی را بررسی کنید.',
    _ => 'دریافت وضعیت بازی انجام نشد. اتصال را بررسی و دوباره تلاش کنید.',
  };
}
