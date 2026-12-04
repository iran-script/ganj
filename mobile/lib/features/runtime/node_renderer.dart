import 'package:flutter/material.dart';

import '../../app/nexo_theme.dart';
import '../../core/errors/api_error.dart';
import '../location/location_page.dart';
import '../qr/qr_scanner_page.dart';
import 'media_reveal_card.dart';
import 'evidence_card.dart';

class NodeRenderer extends StatelessWidget {
  const NodeRenderer(
      {required this.node,
      required this.sessionId,
      required this.onSubmit,
      this.onEvidenceChanged,
      super.key});

  final Map<String, dynamic> node;
  final String sessionId;
  final Future<void> Function(Map<String, dynamic>) onSubmit;

  final Future<void> Function()? onEvidenceChanged;

  String get type => (node['node_type'] as String? ?? '').toUpperCase();
  Map<String, dynamic> get config =>
      (node['config'] as Map<String, dynamic>?) ?? {};

  Future<void> submitSafely(
      BuildContext context, Map<String, dynamic> value) async {
    try {
      await onSubmit(value);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error is ApiError
                ? error.userMessage
                : 'ارسال انجام نشد. دوباره تلاش کنید.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (type == 'AR' || type.startsWith('AR ')) {
      return const _UnavailableCard(title: 'قابلیت AR در این نسخه فعال نیست.');
    }
    if (type == 'QR') {
      return Card(
          child: ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('اسکن کد QR'),
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => QrScannerPage(
                          sessionId: sessionId,
                          onValue: (value) =>
                              onSubmit({'qr_token': value}))))));
    }
    if (type == 'MEDIAREVEAL') {
      return MediaRevealCard(
          key: ValueKey(node['id']),
          node: node,
          onContinue: () => submitSafely(context, {'acknowledged': true}));
    }
    if (['PHOTOSUBMISSION', 'AUDIOSUBMISSION', 'FILESUBMISSION']
        .contains(type)) {
      return EvidenceCard(
          key: ValueKey(node['id']),
          node: node,
          sessionId: sessionId,
          onChanged: onEvidenceChanged);
    }
    if (type.contains('GPS') || type == 'CHECKPOINT') {
      return Card(
          child: ListTile(
              leading: const Icon(Icons.location_on),
              title: const Text('موقعیتم را بررسی کن'),
              subtitle: (config['checkpoint'] as Map?)?['name'] is String
                  ? Text('مقصد: ${(config['checkpoint'] as Map)['name']}')
                  : null,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => LocationPage(
                          sessionId: sessionId, onLocation: onSubmit)))));
    }
    if (type == 'MULTIPLE CHOICE') {
      final options = config['options'];
      final choices = options is Map
          ? Map<String, String>.fromEntries(options.entries
              .where((entry) => entry.key is String && entry.value is String)
              .map((entry) =>
                  MapEntry(entry.key as String, entry.value as String)))
          : <String, String>{};
      if (choices.isEmpty) {
        return const _UnavailableCard(
            title: 'گزینه‌های این سؤال در دسترس نیستند. صفحه را تازه کنید.');
      }
      return _ChoiceCard(
        key: ValueKey(node['id']),
        options: choices,
        multiSelect: config['multi_select'] == true,
        prompt: config['prompt'] as String? ?? '',
        onSubmit: (value) => submitSafely(context, value),
      );
    }
    if (type.contains('PUZZLE') ||
        type.contains('TEXT ANSWER') ||
        type == 'PASSWORD') {
      return _AnswerCard(
          onSubmit: (value) => submitSafely(context, value),
          prompt: config['prompt'] as String? ?? 'پاسخ را وارد کنید.');
    }
    if (['TEAM TOGETHER', 'TEAMTOGETHER', 'BARRIER', 'RELAY'].contains(type)) {
      return _ProgressCard(
          node: node, onSubmit: (value) => submitSafely(context, value));
    }
    if (type == 'MESSAGE' ||
        type == 'SHOW MESSAGE' ||
        type == 'SPLITINFORMATION') {
      return _AcknowledgeCard(
          text: config['text'] as String? ?? config['prompt'] as String? ?? '',
          onSubmit: (value) => submitSafely(context, value));
    }
    if (type == 'FINISH') {
      return _AcknowledgeCard(
          text: 'به مرحله پایانی رسیدید. پایان بازی را تأیید کنید.',
          onSubmit: (value) => submitSafely(context, value));
    }
    if (type == 'WAIT') {
      return const _UnavailableCard(
          title: 'این مرحله تا زمان مجاز منتظر می‌ماند.');
    }
    if (type == 'TIME') {
      return config['mode'] == 'DELAY'
          ? _UnavailableCard(
              title:
                  'در انتظار زمان سرور • ${config['duration_seconds']} ثانیه')
          : _AcknowledgeCard(
              text: config['mode'] == 'TIME_WINDOW'
                  ? 'این مرحله فقط در بازه تعیین‌شده توسط سرور پذیرفته می‌شود.'
                  : 'پیش از پایان مهلت سرور، ادامه را انتخاب کنید.',
              onSubmit: (value) => submitSafely(context, value));
    }
    if (type == 'LIVECHALLENGE') {
      return _AcknowledgeCard(
          text: config['instruction'] as String? ??
              'منتظر چالش GameMaster بمانید؛ پس از تکمیل چالش، ادامه را انتخاب کنید.',
          onSubmit: (value) => submitSafely(context, value));
    }
    if ([
      'CONDITION',
      'SETVARIABLE',
      'CHECKVARIABLE',
      'SCORE',
      'ROLECHECK',
      'ASSIGNROLE',
      'RANDOMPLAYER'
    ].contains(type)) {
      return const _UnavailableCard(title: 'در انتظار مرحله بعد از سرور');
    }
    return const _UnavailableCard(
        title: 'محتوای این مرحله در نسخه فعلی پشتیبانی نمی‌شود.');
  }
}

class _ChoiceCard extends StatefulWidget {
  const _ChoiceCard({
    required this.options,
    required this.multiSelect,
    required this.prompt,
    required this.onSubmit,
    super.key,
  });

  final Map<String, String> options;
  final bool multiSelect;
  final String prompt;
  final Future<void> Function(Map<String, dynamic>) onSubmit;

  @override
  State<_ChoiceCard> createState() => _ChoiceCardState();
}

class _ChoiceCardState extends State<_ChoiceCard> {
  final selected = <String>{};
  bool sending = false;

  @override
  void didUpdateWidget(covariant _ChoiceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.multiSelect != widget.multiSelect) selected.clear();
    selected.removeWhere((key) => widget.options[key] != oldWidget.options[key]);
  }

  Future<void> _submit() async {
    setState(() => sending = true);
    try {
      await widget.onSubmit({'selected_option_refs': selected.toList()});
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.prompt.trim().isNotEmpty)
                Text(widget.prompt,
                    style: Theme.of(context).textTheme.titleLarge),
              if (widget.multiSelect) ...[
                const SizedBox(height: 4),
                const Text('می‌توانید بیش از یک گزینه انتخاب کنید.',
                    style: TextStyle(color: NexoTheme.muted)),
              ],
              const SizedBox(height: 12),
              RadioGroup<String>(
                groupValue: selected.firstOrNull,
                onChanged: (value) => setState(() {
                  selected.clear();
                  if (value != null) selected.add(value);
                }),
                child: Column(
                  children: [
                    for (final option in widget.options.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: NexoTheme.background,
                          borderRadius:
                              BorderRadius.circular(NexoTheme.radiusSmall),
                          clipBehavior: Clip.antiAlias,
                          child: widget.multiSelect
                              ? CheckboxListTile(
                                  title: Text(option.value),
                                  value: selected.contains(option.key),
                                  controlAffinity: ListTileControlAffinity.leading,
                                  onChanged: sending
                                      ? null
                                      : (checked) => setState(() {
                                            if (checked == true) {
                                              selected.add(option.key);
                                            } else {
                                              selected.remove(option.key);
                                            }
                                          }),
                                )
                              : RadioListTile<String>(
                                  value: option.key,
                                  title: Text(option.value),
                                  enabled: !sending,
                                  selected: selected.contains(option.key),
                                  selectedTileColor: NexoTheme.surfaceRaised,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              FilledButton(
                onPressed: sending || selected.isEmpty ? null : _submit,
                child: Text(sending ? 'در حال ثبت…' : 'ثبت پاسخ'),
              ),
            ],
          ),
        ),
      );
}

class _AnswerCard extends StatefulWidget {
  const _AnswerCard({required this.onSubmit, required this.prompt});

  final Future<void> Function(Map<String, dynamic>) onSubmit;
  final String prompt;

  @override
  State<_AnswerCard> createState() => _AnswerCardState();
}

class _AnswerCardState extends State<_AnswerCard> {
  final controller = TextEditingController();
  bool sending = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.prompt),
            const SizedBox(height: 12),
            TextField(
                controller: controller,
                decoration: const InputDecoration(
                    border: OutlineInputBorder(), labelText: 'پاسخ')),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: sending
                    ? null
                    : () async {
                        setState(() => sending = true);
                        await widget.onSubmit({'answer': controller.text});
                        if (mounted) setState(() => sending = false);
                      },
                child: const Text('ارسال'))
          ])));
}

class _AcknowledgeCard extends StatelessWidget {
  const _AcknowledgeCard({required this.text, required this.onSubmit});

  final String text;
  final Future<void> Function(Map<String, dynamic>) onSubmit;

  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(text),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => onSubmit({'acknowledged': true}),
                child: const Text('ادامه'))
          ])));
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.node, required this.onSubmit});

  final Map<String, dynamic> node;
  final Future<void> Function(Map<String, dynamic>) onSubmit;

  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('پیشرفت همکاری تیم'),
            const SizedBox(height: 8),
            Text('پیشرفت: ${node['progress'] ?? 0}'),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => onSubmit({'acknowledged': true}),
                child: const Text('ثبت مشارکت'))
          ])));
}

class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Card(
      child: Padding(padding: const EdgeInsets.all(16), child: Text(title)));
}
