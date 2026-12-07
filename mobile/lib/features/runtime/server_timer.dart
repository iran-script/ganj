import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/nexo_theme.dart';

class ServerTimer extends StatefulWidget {
  const ServerTimer({required this.runtime, super.key});
  final Map<String, dynamic> runtime;
  @override
  State<ServerTimer> createState() => _ServerTimerState();
}

class _ServerTimerState extends State<ServerTimer> {
  Timer? timer;
  int seconds = 0;

  @override
  void initState() {
    super.initState();
    _sync();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => _sync());
  }

  @override
  void didUpdateWidget(covariant ServerTimer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final server =
        (widget.runtime['effective_elapsed_seconds'] as num?)?.toInt();
    if (server == null) return;
    final paused = widget.runtime['status'] == 'PAUSED' ||
        widget.runtime['session_status'] == 'PAUSED';
    final terminal = ['COMPLETED', 'FINISHED', 'CANCELLED']
            .contains(widget.runtime['status']) ||
        ['FINISHED', 'CANCELLED'].contains(widget.runtime['session_status']);
    final serverTime =
        DateTime.tryParse(widget.runtime['server_time'] as String? ?? '');
    final drift = serverTime == null
        ? 0
        : DateTime.now().difference(serverTime).inSeconds;
    final next = paused || terminal ? server : server + drift;
    if (mounted && seconds != next) setState(() => seconds = next);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cached = widget.runtime['_cached'] == true;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Icon(Icons.timer_outlined, color: NexoTheme.amber),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      cached ? 'آخرین زمان تأییدشده تیم' : 'زمان سپری‌شده تیم'),
                  Text(formatElapsed(seconds),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: NexoTheme.amber)),
                ]),
                Text(cached ? 'اتصال قطع شده' : 'همگام با زمان سرور',
                    style: const TextStyle(color: NexoTheme.muted)),
              ],
            )));
  }

  static String formatElapsed(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    return [safe ~/ 3600, (safe ~/ 60) % 60, safe % 60]
        .map((part) => part.toString().padLeft(2, '0'))
        .join(':');
  }
}
