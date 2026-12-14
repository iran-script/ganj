import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/nexo_components.dart';
import '../../app/nexo_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/errors/api_error.dart';

class LitePage extends StatefulWidget {
  const LitePage({required this.auth, super.key});

  final AuthController auth;

  @override
  State<LitePage> createState() => _LitePageState();
}

class _LitePageState extends State<LitePage> {
  late Future<List<Map<String, dynamic>>> games = _games();
  String? error;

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
            if (snapshot.hasError) {
              return NexoErrorView(
                message: snapshot.error is ApiError
                    ? (snapshot.error! as ApiError).userMessage
                    : 'دریافت بازی‌ها انجام نشد. دوباره تلاش کنید.',
                onRetry: () => setState(() => games = _games()),
              );
            }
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
    try {
      final session = await widget.auth.api.post('/lite/games/${game['id']}/start');
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => LitePlayPage(api: widget.auth.api, session: session, gameTitle: game['title'] as String? ?? 'بازی'),
      ));
    } catch (failure) {
      if (!mounted) return;
      setState(() => error = failure is ApiError ? failure.userMessage : 'شروع بازی انجام نشد. دوباره تلاش کنید.');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error!)));
    }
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
  String? error;
  bool locating = false;
  double? latitude;
  double? longitude;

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
    } catch (failure) {
      if (mounted && failure is ApiError) setState(() => error = failure.userMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mission = session['mission'] as Map<String, dynamic>?;
    final progress = session['progress'] as Map<String, dynamic>? ?? const {};
    final finished = session['status'] == 'COMPLETED';
    return Scaffold(
      appBar: AppBar(title: Text(widget.gameTitle)),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (error != null) ...[
          NexoNotice(error!, icon: Icons.error_outline),
          const SizedBox(height: 12),
        ],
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
          if (mission['type'] == 'QR')
            FilledButton.icon(onPressed: busy ? null : _scanQr, icon: const Icon(Icons.qr_code_scanner), label: Text(answer.text.isEmpty ? 'اسکن QR' : 'QR دریافت شد'))
          else if (mission['type'] == 'GPS')
            _GpsAnswer(latitude: latitude, longitude: longitude, loading: locating, onPressed: busy || locating ? null : _locate)
          else if (mission['options'] is List)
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
    } catch (failure) {
      _showError(failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() async {
    setState(() => busy = true);
    try {
      final mission = session['mission'] as Map<String, dynamic>?;
      final body = mission?['type'] == 'GPS' ? {'latitude': latitude, 'longitude': longitude} : {'answer': answer.text};
      final result = await widget.api.post('/lite/sessions/${session['id']}/submit', body: body);
      if (mounted) setState(() { session = result; answer.clear(); hintShown = false; latitude = null; longitude = null; error = null; });
    } catch (failure) {
      _showError(failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _scanQr() async {
    final value = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _LiteQrScannerPage()));
    if (value != null && mounted) setState(() { answer.text = value; error = null; });
  }

  Future<void> _locate() async {
    setState(() { locating = true; error = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const ApiError(code: 'LOCATION_INVALID', message: 'سرویس موقعیت مکانی خاموش است.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw const ApiError(code: 'LOCATION_INVALID', message: 'مجوز موقعیت مکانی داده نشده است.');
      }
      final position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
      if (mounted) setState(() { latitude = position.latitude; longitude = position.longitude; });
    } catch (failure) {
      _showError(failure);
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  void _showError(Object failure) {
    if (!mounted) return;
    setState(() => error = failure is ApiError ? failure.userMessage : 'عملیات انجام نشد. دوباره تلاش کنید.');
  }
}

class _GpsAnswer extends StatelessWidget {
  const _GpsAnswer({required this.latitude, required this.longitude, required this.loading, required this.onPressed});
  final double? latitude;
  final double? longitude;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(onPressed: onPressed, icon: const Icon(Icons.my_location), label: Text(loading ? 'در حال دریافت موقعیت…' : 'دریافت موقعیت فعلی')),
        if (latitude != null && longitude != null) Text('موقعیت دریافت شد: ${latitude!.toStringAsFixed(6)}، ${longitude!.toStringAsFixed(6)}', textAlign: TextAlign.center),
      ]);
}

class _LiteQrScannerPage extends StatefulWidget {
  const _LiteQrScannerPage();

  @override
  State<_LiteQrScannerPage> createState() => _LiteQrScannerPageState();
}

class _LiteQrScannerPageState extends State<_LiteQrScannerPage> {
  bool handled = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('اسکن QR مأموریت')),
        body: MobileScanner(onDetect: (capture) {
          if (handled) return;
          final value = capture.barcodes.map((barcode) => barcode.rawValue).whereType<String>().firstOrNull;
          if (value == null || value.isEmpty) return;
          handled = true;
          Navigator.of(context).pop(value);
        }),
      );
}
