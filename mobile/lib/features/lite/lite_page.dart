import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/nexo_components.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';

class LitePage extends StatefulWidget {
  const LitePage({required this.auth, super.key});

  final AuthController auth;

  @override
  State<LitePage> createState() => _LitePageState();
}

class _LitePageState extends State<LitePage> {
  late Future<List<Map<String, dynamic>>> games = _games();

  Future<List<Map<String, dynamic>>> _games() async {
    final response = await widget.auth.api.get('/lite/games');
    return (response['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('بازی‌های سریع NEXO')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: games,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const NexoLoading(message: 'در حال دریافت بازی‌ها…');
            }
            final items = snapshot.data!;
            if (items.isEmpty) {
              return const NexoEmptyView(
                title: 'بازی منتشرشده‌ای نیست',
                message: 'به‌زودی بازی‌های جدید اینجا نمایش داده می‌شوند.',
              );
            }
            return RefreshIndicator(
              onRefresh: () async => setState(() => games = _games()),
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _GameCard(
                  game: items[index],
                  onStart: () => _start(items[index]),
                ),
              ),
            );
          },
        ),
      );

  Future<void> _start(Map<String, dynamic> game) async {
    final session = await widget.auth.api.post('/lite/games/${game['id']}/start');
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LitePlayPage(
        api: widget.auth.api,
        session: session,
        gameTitle: game['title'] as String? ?? 'بازی',
      ),
    ));
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.game, required this.onStart});

  final Map<String, dynamic> game;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(game['title'] as String? ?? 'بازی', style: Theme.of(context).textTheme.titleLarge),
            if ((game['description'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 8),
              Text(game['description'] as String),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: onStart, icon: const Icon(Icons.play_arrow), label: const Text('شروع بازی')),
          ]),
        ),
      );
}

class LitePlayPage extends StatefulWidget {
  const LitePlayPage({required this.api, required this.session, required this.gameTitle, super.key});

  final ApiClient api;
  final Map<String, dynamic> session;
  final String gameTitle;

  @override
  State<LitePlayPage> createState() => _LitePlayPageState();
}

class _LitePlayPageState extends State<LitePlayPage> {
  late Map<String, dynamic> session = widget.session;
  final answer = TextEditingController();
  Timer? syncTimer;
  bool busy = false;
  bool hintShown = false;

  @override
  void initState() {
    super.initState();
    syncTimer = Timer.periodic(const Duration(seconds: 8), (_) => _sync());
  }

  @override
  void dispose() {
    syncTimer?.cancel();
    answer.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    if (busy || session['status'] != 'ACTIVE') return;
    try {
      final value = await widget.api.get('/lite/sessions/${session['id']}');
      if (mounted) setState(() => session = value);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final mission = session['mission'] as Map<String, dynamic>?;
    final progress = session['progress'] as Map<String, dynamic>? ?? const {};
    final finished = session['status'] == 'COMPLETED';
    return Scaffold(
      appBar: AppBar(title: Text(widget.gameTitle)),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('امتیاز: ${session['score'] ?? 0}', style: Theme.of(context).textTheme.titleMedium),
          Text('${progress['completed'] ?? 0} از ${progress['total'] ?? 0}', style: Theme.of(context).textTheme.titleMedium),
        ]),
        const SizedBox(height: 16),
        if (finished) ...[
          const Icon(Icons.emoji_events, size: 72, color: Colors.amber),
          const SizedBox(height: 12),
          Text('بازی تمام شد!', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('امتیاز نهایی: ${session['score'] ?? 0}', textAlign: TextAlign.center),
        ] else if (mission != null) ...[
          Text(mission['title'] as String? ?? 'مأموریت', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          Text(mission['prompt'] as String? ?? ''),
          const SizedBox(height: 18),
          if (mission['options'] is List)
            for (final option in (mission['options'] as List))
              ListTile(
                leading: ChoiceChip(
                  label: Text(option.toString()),
                  selected: answer.text == option.toString(),
                  onSelected: (_) => setState(() => answer.text = option.toString()),
                ),
              )
          else
            TextField(controller: answer, decoration: const InputDecoration(labelText: 'پاسخ', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: busy ? null : _hint, icon: const Icon(Icons.lightbulb_outline), label: const Text('دریافت راهنما')),
          if (hintShown) ...[
            const SizedBox(height: 10),
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(session['guide'] as String? ?? 'راهنمایی برای این مأموریت ثبت نشده است.'))),
          ],
          const SizedBox(height: 10),
          FilledButton(onPressed: busy ? null : _submit, child: Text(busy ? 'در حال بررسی…' : 'ثبت پاسخ')),
        ],
      ]),
    );
  }

  Future<void> _hint() async {
    setState(() => busy = true);
    try {
      final result = await widget.api.post('/lite/sessions/${session['id']}/hint');
      if (mounted) setState(() { session = {...session, 'guide': result['guide']}; hintShown = true; });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() async {
    setState(() => busy = true);
    try {
      final result = await widget.api.post('/lite/sessions/${session['id']}/submit', body: {'answer': answer.text});
      if (mounted) setState(() { session = result; answer.clear(); hintShown = false; });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
