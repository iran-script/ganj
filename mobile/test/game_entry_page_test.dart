import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexo_player/core/api/api_client.dart';
import 'package:nexo_player/core/auth/auth_controller.dart';
import 'package:nexo_player/core/offline/local_database.dart';
import 'package:nexo_player/core/offline/offline_identity.dart';
import 'package:nexo_player/core/storage/secure_store.dart';
import 'package:nexo_player/features/player/game_entry_page.dart';

const _userId = 'user-1';
const _teamId = 'team-1';
const _sessionId = 'session-1';

class _Store extends SecureStore {
  final values = <String, String>{
    'nexo.device_id': '9b93408e-778f-4619-b4f5-c01ea395b895'
  };

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _Database extends LocalDatabase {
  @override
  Future<void> clearCache() async {}
}

http.Response _response(Object value, [int status = 200]) => http.Response(
      jsonEncode({'data': value}),
      status,
      headers: const {'content-type': 'application/json'},
    );

Map<String, dynamic> _team(
        {String captain = _userId, int memberCount = 4, bool? eligible}) =>
    {
      'id': _teamId,
      'name': 'طھغŒظ… ط¢ط¨غŒ',
      'status': 'ACTIVE',
      'captain_user_id': captain,
      'captain': {'id': captain, 'name': 'ع©ط§ظ¾غŒطھط§ظ†'},
      'members': [
        for (var index = 0; index < memberCount; index++)
          {
            'user_id': index == 0 ? _userId : 'member-$index',
            'status': 'ACTIVE'
          },
      ],
      'eligible_for_game': eligible ?? memberCount >= 4,
    };

Map<String, dynamic> _session({
  String status = 'REGISTRATION',
  List<dynamic> teams = const [],
  String? scheduledStartAt,
  Map<String, dynamic>? rules,
}) =>
    {
      'id': _sessionId,
      'game_id': 'game-1',
      'status': status,
      'scheduled_start_at': scheduledStartAt,
      'game_rules': rules ??
          const {
            'min_team_members': 4,
            'max_team_members': 8,
            'min_teams': 1,
            'max_teams': 5,
            'require_device_binding': true,
            'require_player_readiness': true,
            'start_mode': 'MANUAL',
          },
      'teams': teams,
    };

AuthController _auth(ApiClient api, {String id = _userId}) => AuthController(
      api,
      database: _Database(),
      identity: OfflineIdentity(),
    )..user = {'id': id, 'name': 'ط¨ط§ط²غŒع©ظ†'};

Widget _host(Widget child) => MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: child),
    );

void main() {
  testWidgets('on-demand captain creates and starts a solo team session', (tester) async {
    final requests = <String>[];
    var sessionExists = false;
    final rules = <String, dynamic>{
      'min_team_members': 1,
      'max_team_members': 1,
      'min_teams': 1,
      'max_teams': 5,
      'require_device_binding': true,
      'require_player_readiness': true,
      'start_mode': 'ON_DEMAND',
    };
    Map<String, dynamic> state({String status = 'REGISTRATION'}) => _session(
          status: status,
          rules: rules,
          teams: sessionExists
              ? [
                  {
                    'team_id': _teamId,
                    'name': 'solo',
                    'status': 'READY',
                    'players': [
                      {
                        'user': {'id': _userId},
                        'status': 'READY',
                        'device_bound': true,
                      },
                    ],
                  },
                ]
              : const [],
        );
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/game-sessions')) return _response(sessionExists ? [state()] : []);
        if (request.url.path.endsWith('/teams')) return _response([_team(memberCount: 1, eligible: true)]);
        if (request.url.path.endsWith('/on-demand-sessions')) {
          sessionExists = true;
          return _response(state());
        }
        if (request.url.path.endsWith('/on-demand-start')) return _response(state());
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'game', 'start_mode': 'ON_DEMAND', 'min_team_members': 1, 'max_team_members': 1},
    )));
    await tester.pumpAndSettle();
    expect(find.text('ورود و شروع بازی'), findsOneWidget);

    await tester.tap(find.text('ورود و شروع بازی'));
    await tester.pumpAndSettle();
    expect(requests, contains('/api/v1/games/game-1/on-demand-sessions'));
    expect(find.text('شروع بازی برای تیم من'), findsOneWidget);

    await tester.tap(find.text('شروع بازی برای تیم من'));
    await tester.pumpAndSettle();
    expect(requests, contains('/api/v1/game-sessions/session-1/on-demand-start'));
    auth.dispose();
  });

  testWidgets('captain sees one simple team entry action', (tester) async {
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([_session()]);
        }
        if (request.url.path.endsWith('/teams')) return _response([_team()]);
        throw StateError('Unexpected ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'ط´ظ‡ط± ط¨ط§ط²غŒ'},
    )));
    await tester.pumpAndSettle();

    expect(find.byType(FilledButton), findsOneWidget);
    auth.dispose();
  });

  testWidgets('captain registers team then binds device and becomes ready',
      (tester) async {
    final requests = <String>[];
    var registered = false;
    var ready = false;
    var bound = false;
    Map<String, dynamic> sessionState() => _session(
          status: ready ? 'READY' : 'REGISTRATION',
          teams: registered
              ? [
                  {
                    'team_id': _teamId,
                    'name': 'team',
                    'status': 'REGISTERED',
                    'players': [
                      {
                        'user': {'id': _userId},
                        'status': ready ? 'READY' : 'JOINED',
                        'device_bound': bound,
                      }
                    ],
                  }
                ]
              : const [],
        );
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([sessionState()]);
        }
        if (request.url.path.endsWith('/teams')) return _response([_team()]);
        if (request.url.path.endsWith('/register-team')) {
          registered = true;
          return _response(sessionState());
        }
        if (request.url.path.endsWith('/bind-device')) {
          bound = true;
          return _response({});
        }
        if (request.url.path.endsWith('/ready')) {
          ready = true;
          return _response(sessionState());
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'game'},
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(
        requests, contains('/api/v1/game-sessions/$_sessionId/register-team'));
    expect(find.byType(FilledButton), findsOneWidget);

    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(requests, contains('/api/v1/game-sessions/$_sessionId/bind-device'));
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(requests, contains('/api/v1/game-sessions/$_sessionId/ready'));
    auth.dispose();
  });

  testWidgets(
      'solo game accepts one captain without readiness or device binding',
      (tester) async {
    final requests = <String>[];
    var registered = false;
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(
                rules: const {
                  'min_team_members': 1,
                  'max_team_members': 1,
                  'min_teams': 1,
                  'max_teams': 1,
                  'require_device_binding': false,
                  'require_player_readiness': false,
                  'start_mode': 'MANUAL',
                },
                teams: registered
                    ? [
                        {
                          'team_id': _teamId,
                          'name': 'Solo',
                          'status': 'REGISTERED',
                          'players': [
                            {
                              'user': {'id': _userId},
                              'status': 'JOINED',
                              'device_bound': true
                            }
                          ]
                        }
                      ]
                    : const [])
          ]);
        }
        if (request.url.path.endsWith('/teams')) {
          return _response([_team(memberCount: 1, eligible: false)]);
        }
        if (request.url.path.endsWith('/register-team')) {
          registered = true;
          return _response({});
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {
        'id': 'game-1',
        'name': 'Solo',
        'min_team_members': 1,
        'max_team_members': 1,
        'require_device_binding': false,
        'require_player_readiness': false
      },
    )));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(
        requests, contains('/api/v1/game-sessions/$_sessionId/register-team'));
    expect(requests,
        isNot(contains('/api/v1/game-sessions/$_sessionId/bind-device')));
    expect(
        requests, isNot(contains('/api/v1/game-sessions/$_sessionId/ready')));
    auth.dispose();
  });

  testWidgets(
      'fresh session rules override stale game card rules for solo entry',
      (tester) async {
    final requests = <String>[];
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(rules: const {
              'min_team_members': 1,
              'max_team_members': 1,
              'min_teams': 1,
              'max_teams': 1,
              'require_device_binding': false,
              'require_player_readiness': false,
              'start_mode': 'MANUAL',
            })
          ]);
        }
        if (request.url.path.endsWith('/teams')) {
          return _response([_team(memberCount: 1, eligible: false)]);
        }
        if (request.url.path.endsWith('/register-team')) {
          return _response(_session(rules: const {
            'min_team_members': 1,
            'max_team_members': 1,
            'min_teams': 1,
            'max_teams': 1,
            'require_device_binding': false,
            'require_player_readiness': false,
            'start_mode': 'MANUAL',
          }));
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {
        'id': 'game-1',
        'name': 'game',
        'min_team_members': 4,
        'max_team_members': 8,
      },
    )));
    await tester.pumpAndSettle();

    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(
        requests, contains('/api/v1/game-sessions/$_sessionId/register-team'));
    auth.dispose();
  });

  testWidgets('ordinary member can refresh after captain registers the team',
      (tester) async {
    var registered = false;
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(
                teams: registered
                    ? [
                        {
                          'team_id': _teamId,
                          'name': 'team',
                          'status': 'REGISTERED',
                          'players': [
                            {
                              'user': {'id': _userId},
                              'status': 'JOINED',
                              'device_bound': true
                            }
                          ],
                        }
                      ]
                    : const [])
          ]);
        }
        if (request.url.path.endsWith('/teams')) {
          return _response([_team(captain: 'captain-2')]);
        }
        throw StateError('Unexpected ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'game'},
    )));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.text('ط¸ث†ط·آ±ط¸ث†ط·آ¯ ط·آ¨ط·آ§ ط·آ§ط؛إ’ط¸â€  ط·ع¾ط؛إ’ط¸â€¦'),
        findsNothing);
    registered = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
    auth.dispose();
  });

  testWidgets('captain with an undersized team sees team readiness action',
      (tester) async {
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([_session()]);
        }
        if (request.url.path.endsWith('/teams')) {
          return _response([_team(memberCount: 2)]);
        }
        throw StateError('Unexpected ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'game'},
    )));
    await tester.pumpAndSettle();

    expect(find.textContaining('2'), findsOneWidget);
    expect(find.byIcon(Icons.manage_accounts_outlined), findsOneWidget);
    expect(find.text('ط¸ث†ط·آ±ط¸ث†ط·آ¯ ط·آ¨ط·آ§ ط·آ§ط؛إ’ط¸â€  ط·ع¾ط؛إ’ط¸â€¦'),
        findsNothing);
    auth.dispose();
  });
  testWidgets('registered player gets only the readiness action',
      (tester) async {
    final requests = <String>[];
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(teams: [
              {
                'team_id': _teamId,
                'name': 'طھغŒظ… ط¢ط¨غŒ',
                'status': 'REGISTERED',
                'players': [
                  {
                    'user': {'id': _userId, 'name': 'ط¨ط§ط²غŒع©ظ†'},
                    'status': 'JOINED',
                    'device_bound': true
                  },
                ],
              }
            ])
          ]);
        }
        if (request.url.path.endsWith('/teams')) return _response([_team()]);
        if (request.url.path.endsWith('/bind-device')) return _response({});
        if (request.url.path.endsWith('/ready')) {
          return _response(_session(status: 'READY', teams: [
            {
              'team_id': _teamId,
              'name': 'طھغŒظ… ط¢ط¨غŒ',
              'status': 'REGISTERED',
              'players': [
                {
                  'user': {'id': _userId},
                  'status': 'READY',
                  'device_bound': true
                },
              ],
            }
          ]));
        }
        throw StateError('Unexpected ${request.method} ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'ط´ظ‡ط± ط¨ط§ط²غŒ'},
    )));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    expect(requests, contains('/api/v1/game-sessions/$_sessionId/ready'));
    expect(requests,
        isNot(contains('/api/v1/game-sessions/$_sessionId/bind-device')));
    auth.dispose();
  });

  testWidgets('ready player sees waiting message and no repeated button',
      (tester) async {
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(teams: [
              {
                'team_id': _teamId,
                'name': 'طھغŒظ… ط¢ط¨غŒ',
                'status': 'REGISTERED',
                'players': [
                  {
                    'user': {'id': _userId},
                    'status': 'READY',
                    'device_bound': true
                  },
                ],
              }
            ])
          ]);
        }
        if (request.url.path.endsWith('/teams')) return _response([_team()]);
        throw StateError('Unexpected ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'ط´ظ‡ط± ط¨ط§ط²غŒ'},
    )));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    auth.dispose();
  });

  testWidgets('multiple distinguishable sessions ask which one to open',
      (tester) async {
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(scheduledStartAt: '2030-01-01T10:00:00Z'),
            {
              ..._session(),
              'id': 'session-2',
              'scheduled_start_at': '2030-01-01T12:00:00Z'
            },
          ]);
        }
        if (request.url.path.endsWith('/teams')) return _response([_team()]);
        throw StateError('Unexpected ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'ط´ظ‡ط± ط¨ط§ط²غŒ'},
    )));
    await tester.pumpAndSettle();

    expect(find.byType(ListTile), findsNWidgets(2));
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
    auth.dispose();
  });

  testWidgets('multiple sessions without a real time marker stay ambiguous',
      (tester) async {
    final api = ApiClient(
      store: _Store(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/game-sessions')) {
          return _response([
            _session(),
            {..._session(), 'id': 'session-2'},
          ]);
        }
        if (request.url.path.endsWith('/teams')) return _response([_team()]);
        throw StateError('Unexpected ${request.url.path}');
      }),
    );
    final auth = _auth(api);
    await tester.pumpWidget(_host(GameEntryPage(
      auth: auth,
      game: const {'id': 'game-1', 'name': 'ط´ظ‡ط± ط¨ط§ط²غŒ'},
    )));
    await tester.pumpAndSettle();

    expect(find.byType(FilledButton), findsNothing);
    auth.dispose();
  });
}
