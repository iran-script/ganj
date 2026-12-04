import 'package:flutter/material.dart';

import '../../app/nexo_components.dart';
import '../../app/nexo_theme.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../rooms/room_pages.dart';

class GamesPage extends StatefulWidget {
  const GamesPage({required this.auth, super.key});

  final AuthController auth;

  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  late Future<List<Map<String, dynamic>>> games = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final response = await widget.auth.api.get('/games');
    return (response['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((game) => game['status'] == 'ACTIVE')
        .toList(growable: false);
  }

  Future<void> _refresh() async {
    setState(() => games = _load());
    try {
      await games;
    } catch (_) {
      // The error view provides the retry action.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('بازی‌ها')),
        body: SafeArea(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: games,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done &&
                  !snapshot.hasData) {
                return const NexoLoading(message: 'در حال دریافت بازی‌ها…');
              }
              if (snapshot.hasError && !snapshot.hasData) {
                final offline = ApiClient.isNetworkFailure(snapshot.error!);
                return NexoErrorView(
                  message: offline
                      ? 'برای دیدن بازی‌ها به اینترنت وصل شوید.'
                      : 'دریافت بازی‌ها انجام نشد. دوباره تلاش کنید.',
                  offline: offline,
                  onRetry: _refresh,
                );
              }

              final availableGames = snapshot.data ?? const [];
              return RefreshIndicator(
                onRefresh: _refresh,
                child: NexoPageBody(
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      const NexoCityHeader(
                        eyebrow: 'گنج',
                        title: 'کدام بازی را شروع کنیم؟',
                        body: 'یک بازی انتخاب کنید و اتاق تیم‌تان را باز کنید.',
                      ),
                      if (availableGames.isEmpty)
                        const NexoEmptyView(
                          title: 'فعلاً بازی‌ای در دسترس نیست',
                          message: 'برای بررسی دوباره، صفحه را پایین بکشید.',
                          icon: Icons.explore_outlined,
                        ),
                      for (final game in availableGames)
                        _GameCard(
                          game: game,
                          onOpen: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  RoomListPage(auth: widget.auth, game: game),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        bottomNavigationBar: const NexoBottomNavigation(selectedIndex: 1),
      );
}


class _GameCard extends StatelessWidget {
  const _GameCard({required this.game, required this.onOpen});

  final Map<String, dynamic> game;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final city = (game['city'] as String? ?? '').trim();
    final description = (game['description'] as String? ?? '').trim();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: NexoTheme.surfaceRaised,
                    foregroundColor: NexoTheme.amber,
                    child: Icon(Icons.explore_outlined),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      game['name'] as String? ?? 'بازی',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              if (city.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(city, style: const TextStyle(color: NexoTheme.muted)),
              ],
              if (description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 12),
              const Text('دیدن اتاق‌ها',
                  style: TextStyle(
                      color: NexoTheme.amber, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}
