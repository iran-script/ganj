import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexo_player/core/api/api_client.dart';
import 'package:nexo_player/core/auth/auth_controller.dart';
import 'package:nexo_player/core/storage/secure_store.dart';
import 'package:nexo_player/features/rooms/room_pages.dart';
import 'package:nexo_player/features/rooms/room_repository.dart';
import 'package:nexo_player/features/runtime/gameplay_page.dart';

class _MemoryStore extends SecureStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

Map<String, dynamic> roomJson(
        {String status = 'OPEN',
        int teams = 1,
        List<Map<String, dynamic>> teamData = const []}) =>
    {
      'id': '8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f',
      'game_id': '77b30ca7-b55e-40c2-a0a7-21e078b80d4f',
      'game_name': 'City game',
      'city': 'Tehran',
      'name': 'North room',
      'status': status,
      'session_status': 'REGISTRATION',
      'capacity': 5,
      'team_count': teams,
      'teams': teamData,
    };

Map<String, dynamic> myTeamJson() => {
      'id': 'bdc970a0-e5bd-432a-9877-a5e3e1e7610f',
      'name': 'تیم من',
      'status': 'ACTIVE',
      'captain_user_id': 'captain-public-id',
      'captain': {'id': 'captain-public-id', 'name': 'سرپرست'},
      'members': [
        for (var i = 0; i < 4; i++) {'user_id': 'member-$i'}
      ],
      'member_count': 4,
      'eligible_for_game': true,
    };

http.Response _json(Object data, [int status = 200]) => http.Response(
      jsonEncode({'data': data}),
      status,
      headers: const {'content-type': 'application/json'},
    );

void main() {
  testWidgets('room offers readiness and then entry for the registered player',
      (tester) async {
    const sessionId = 'c2dac3c1-c5ff-4460-acc3-afa17b671e30';
    final team = myTeamJson();
    var playerStatus = 'JOINED';
    var teammateStatus = 'JOINED';
    var sessionStatus = 'READY';
    var statusUnavailable = false;
    Map<String, dynamic> session() => {
          'id': sessionId,
          'status': sessionStatus,
          'teams': [
            {
              'team_id': team['id'],
              'name': team['name'],
              'status': sessionStatus == 'RUNNING' ? 'ACTIVE' : 'REGISTERED',
              'players': [
                {'user_id': 'captain-public-id', 'name': 'سرپرست', 'status': playerStatus},
                {'user_id': 'teammate-id', 'name': 'سارا', 'status': teammateStatus},
              ],
            },
          ],
        };
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/teams')) return _json([team]);
        if (path.endsWith('/state')) {
          if (statusUnavailable) {
            return _json({'error': {'code': 'NETWORK_ERROR'}}, 503);
          }
          return _json(session());
        }
        if (path.endsWith('/players/me/runtime')) {
          expect(path, contains('/game-sessions/$sessionId/'));
          return _json({'status': 'ACTIVE', 'team_id': team['id']});
        }
        if (path.endsWith('/bind-device')) return _json(session());
        if (path.endsWith('/ready')) {
          expect(jsonDecode(request.body), {'ready': true});
          playerStatus = 'READY';
          return _json(session());
        }
        expect(path, contains('/rooms/'));
        return _json({
          ...roomJson(teamData: [
            {'id': team['id'], 'name': team['name'], 'actor_is_member': true},
          ]),
          'session_id': sessionId,
          'session_status': sessionStatus,
        });
      }),
    );
    final auth = AuthController(api)..user = {'id': 'captain-public-id'};
    await tester.pumpWidget(MaterialApp(
      home: RoomDetailPage(
        auth: auth,
        roomId: roomJson()['id'] as String,
        repository: RoomRepository(api),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('ورود به بازی'), findsNothing);
    expect(find.text('۰ از ۲ بازیکن آماده‌اند'), findsOneWidget);
    await tester.tap(find.text('آماده‌ام'));
    await tester.pumpAndSettle();
    expect(find.textContaining('آمادگی شما ثبت شد'), findsOneWidget);

    expect(find.text('۱ از ۲ بازیکن آماده‌اند'), findsOneWidget);
    statusUnavailable = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('آخرین وضعیت دریافت‌شده'), findsOneWidget);
    expect(find.text('۱ از ۲ بازیکن آماده‌اند'), findsOneWidget);

    statusUnavailable = false;
    teammateStatus = 'READY';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('۲ از ۲ بازیکن آماده‌اند'), findsOneWidget);
    expect(find.text('سارا • آماده'), findsOneWidget);
    expect(find.textContaining('آخرین وضعیت دریافت‌شده'), findsNothing);

    sessionStatus = 'RUNNING';
    playerStatus = 'ACTIVE';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('ورود به بازی'), findsOneWidget);
    await tester.tap(find.text('ورود به بازی'));
    await tester.pumpAndSettle();
    expect(tester.widget<GameplayPage>(find.byType(GameplayPage)).sessionId,
        sessionId);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('captain can create a room with eligible team and retry safely',
      (tester) async {
    var createAttempts = 0;
    String? firstKey;
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        if (request.url.path.endsWith(
                '/games/77b30ca7-b55e-40c2-a0a7-21e078b80d4f/rooms') &&
            request.method == 'GET') {
          return _json([
            createAttempts >= 2
                ? {...roomJson(), 'name': 'اتاق تازه'}
                : roomJson(),
          ]);
        }
        if (request.url.path.endsWith('/teams') && request.method == 'GET') {
          return _json([myTeamJson()]);
        }
        expect(request.method, 'POST');
        expect(request.url.path,
            endsWith('/games/77b30ca7-b55e-40c2-a0a7-21e078b80d4f/rooms'));
        expect(jsonDecode(request.body), {
          'name': 'اتاق تازه',
          'team_id': 'bdc970a0-e5bd-432a-9877-a5e3e1e7610f',
        });
        createAttempts++;
        firstKey ??= request.headers['Idempotency-Key'];
        expect(request.headers['Idempotency-Key'], firstKey);
        if (createAttempts == 1) {
          return http.Response(
            jsonEncode({
              'error': {'code': 'NETWORK_ERROR', 'message': 'Unavailable'}
            }),
            503,
            headers: const {'content-type': 'application/json'},
          );
        }
        return _json({...roomJson(), 'name': 'اتاق تازه'});
      }),
    );
    final auth = AuthController(api)..user = {'id': 'captain-public-id'};
    await tester.pumpWidget(MaterialApp(
      home: RoomListPage(
        auth: auth,
        game: {'id': '77b30ca7-b55e-40c2-a0a7-21e078b80d4f', 'name': 'بازی'},
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'ساخت اتاق').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'اتاق تازه');
    await tester.tap(find.text('ساخت اتاق').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('ساخت اتاق انجام نشد'), findsOneWidget);
    await tester.tap(find.text('ساخت اتاق').last);
    await tester.pumpAndSettle();

    expect(createAttempts, 2);
    expect(firstKey, isNotEmpty);
    expect(find.text('اتاق تازه'), findsOneWidget);
    auth.dispose();
  });

  testWidgets('captain can add an eligible own team to an open room',
      (tester) async {
    var addRequests = 0;
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        if (request.url.path
                .endsWith('/rooms/8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f') &&
            request.method == 'GET') {
          return _json(roomJson());
        }
        if (request.url.path.endsWith('/teams') && request.method == 'GET') {
          return _json([myTeamJson()]);
        }
        expect(request.method, 'POST');
        expect(request.url.path,
            endsWith('/rooms/8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f/teams'));
        expect(jsonDecode(request.body),
            {'team_id': 'bdc970a0-e5bd-432a-9877-a5e3e1e7610f'});
        expect(request.headers['Idempotency-Key'], isNotEmpty);
        addRequests++;
        return _json(roomJson(teams: 2));
      }),
    );
    final auth = AuthController(api)..user = {'id': 'captain-public-id'};
    await tester.pumpWidget(MaterialApp(
      home: RoomDetailPage(
        auth: auth,
        roomId: '8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f',
        repository: RoomRepository(api),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('افزودن تیم خودم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تیم من'));
    await tester.pumpAndSettle();

    expect(addRequests, 1);
    auth.dispose();
  });

  testWidgets('room and team details show Persian statuses and real capacity',
      (tester) async {
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        if (request.url.path
            .endsWith('/games/77b30ca7-b55e-40c2-a0a7-21e078b80d4f/rooms')) {
          return _json([roomJson()]);
        }
        if (request.url.path
            .endsWith('/rooms/8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f')) {
          return _json(roomJson(teamData: [
            {
              'id': 'team-public-id',
              'name': 'تیم نمونه',
              'captain': 'سرپرست',
              'member_count': 6,
              'eligible': true,
              'actor_is_member': false,
            }
          ]));
        }
        throw StateError('Unexpected request: ${request.url.path}');
      }),
    );
    final auth = AuthController(api)..user = {'id': 'player-public-id'};
    await tester.pumpWidget(MaterialApp(
      home: RoomListPage(
        auth: auth,
        game: {'id': '77b30ca7-b55e-40c2-a0a7-21e078b80d4f', 'name': 'بازی'},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('عضوپذیر'), findsOneWidget);
    await tester.tap(find.text('North room'));
    await tester.pumpAndSettle();

    expect(find.text('تیم نمونه'), findsOneWidget);
    expect(find.text('اعضا: ۶ از ۸ نفر'), findsOneWidget);
    expect(find.textContaining('عضوپذیر'), findsWidgets);
    expect(find.textContaining('team-public-id'), findsNothing);
    auth.dispose();
  });

  testWidgets('room captain can register the room team for a game session',
      (tester) async {
    final team = {
      ...myTeamJson(),
      'members': [
        {'user_id': 'captain-public-id'},
        for (var i = 1; i < 4; i++) {'user_id': 'member-$i'},
      ],
    };
    const sessionId = 'c2dac3c1-c5ff-4460-acc3-afa17b671e30';
    var registered = false;
    Map<String, dynamic> session() => {
          'id': sessionId,
          'game_id': roomJson()['game_id'],
          'status': 'REGISTRATION',
          'teams': [
            if (registered)
              {
                'team_id': team['id'],
                'name': team['name'],
                'players': [
                  {'user_id': 'captain-public-id', 'status': 'JOINED'},
                ],
              },
          ],
        };
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/teams')) return _json([team]);
        if (path.endsWith('/sessions')) {
          expect(path, endsWith('/games/${roomJson()['game_id']}/sessions'));
          return _json([session()]);
        }
        if (path.endsWith('/register-team')) {
          expect(jsonDecode(request.body), {'team_id': team['id']});
          registered = true;
          return _json(session());
        }
        expect(path, contains('/rooms/'));
        return _json(roomJson(teamData: [
          {'id': team['id'], 'name': team['name'], 'actor_is_member': true},
        ]));
      }),
    );
    final auth = AuthController(api)..user = {'id': 'captain-public-id'};
    await tester.pumpWidget(MaterialApp(
      home: RoomDetailPage(
        auth: auth,
        roomId: roomJson()['id'] as String,
        repository: RoomRepository(api),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دیدن نوبت‌های این بازی'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ثبت‌نام تیم من در نشست'));
    await tester.pumpAndSettle();
    expect(registered, isTrue);
    expect(find.text('اعلام آمادگی با این دستگاه'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('joining from a room uses the authorized team invite endpoint',
      (tester) async {
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        if (request.url.path
            .endsWith('/rooms/8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f')) {
          return _json(roomJson(status: 'FULL', teams: 5, teamData: [
            {'id': 'team-public-id', 'name': 'تیم مقصد', 'member_count': 4},
          ]));
        }
        expect(request.method, 'POST');
        expect(request.url.path, endsWith('/teams/join'));
        expect(jsonDecode(request.body), {
          'invite_code': 'invite-123',
          'room_id': '8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f',
        });
        expect(request.headers['Idempotency-Key'], isNotEmpty);
        return _json({
          'id': 'team-public-id',
          'name': 'تیم مقصد',
          'status': 'ACTIVE',
          'captain_user_id': 'captain-public-id',
          'captain': {'name': 'سرپرست'},
          'members': const [],
          'eligible_for_game': true,
        });
      }),
    );
    final auth = AuthController(api)..user = {'id': 'player-public-id'};
    await tester.pumpWidget(MaterialApp(
      home: RoomDetailPage(
        auth: auth,
        roomId: '8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f',
        repository: RoomRepository(api),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عضویت در تیم با کد دعوت'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'invite-123');
    await tester.tap(find.text('عضویت').last);
    await tester.pumpAndSettle();

    expect(find.text('به تیم «تیم مقصد» پیوستید.'), findsOneWidget);
    auth.dispose();
  });

  test('room repository lists and parses server room status and teams',
      () async {
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path,
            endsWith('/games/77b30ca7-b55e-40c2-a0a7-21e078b80d4f/rooms'));
        return _json([roomJson(status: 'FULL', teams: 5)]);
      }),
    );

    final rooms =
        await RoomRepository(api).list('77b30ca7-b55e-40c2-a0a7-21e078b80d4f');

    expect(rooms.single.status, 'FULL');
    expect(rooms.single.sessionStatus, 'REGISTRATION');
    expect(rooms.single.teamCount, 5);
    expect(rooms.single.city, 'Tehran');
  });

  test('room mutations send the requested payload and stable idempotency key',
      () async {
    final api = ApiClient(
      store: _MemoryStore(),
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers['Idempotency-Key'], 'operation-key-001');
        if (request.url.path
            .endsWith('/games/77b30ca7-b55e-40c2-a0a7-21e078b80d4f/rooms')) {
          expect(jsonDecode(request.body), {
            'name': 'North room',
            'team_id': 'bdc970a0-e5bd-432a-9877-a5e3e1e7610f',
          });
        } else {
          expect(request.url.path,
              endsWith('/rooms/8ba17bf6-1d3e-4f05-a0a7-21e078b80d4f/teams'));
          expect(jsonDecode(request.body),
              {'team_id': 'bdc970a0-e5bd-432a-9877-a5e3e1e7610f'});
        }
        return _json(roomJson(teams: 2));
      }),
    );
    final repository = RoomRepository(api);

    final created = await repository.create(
      '77b30ca7-b55e-40c2-a0a7-21e078b80d4f',
      'North room',
      'bdc970a0-e5bd-432a-9877-a5e3e1e7610f',
      'operation-key-001',
    );
    final joined = await repository.addTeam(
      created.id,
      'bdc970a0-e5bd-432a-9877-a5e3e1e7610f',
      'operation-key-001',
    );

    expect(joined.teamCount, 2);
  });
}
