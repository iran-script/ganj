<?php

namespace Tests\Feature;

use App\Models\GameSessionPlayer;
use App\Services\Games\SessionService;
use App\Services\Outbox\OutboxPublisher;
use App\Services\Outbox\OutboxService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Broadcast;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Redis;
use Illuminate\Support\Str;
use Tests\GameSessionFixtures;
use Tests\TestCase;

class BroadcastingAuthTest extends TestCase
{
    use GameSessionFixtures, RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        config([
            'nexo-realtime.enabled' => true,
            'broadcasting.default' => 'reverb',
        ]);
        Broadcast::forgetDrivers();
        require base_path('routes/channels.php');
    }

    public function test_broadcast_auth_requires_an_authenticated_active_device(): void
    {
        $this->postJson('/broadcasting/auth', [
            'socket_id' => '123.456',
            'channel_name' => 'private-nexo.session.'.fake()->uuid(),
        ])->assertUnauthorized();
    }

    public function test_registered_player_can_authorize_their_private_session_and_team_channels(): void
    {
        $this->adapters();
        [, , $session] = $this->sessionFixture();
        $team = $this->registerFixture($session);
        $device = $this->authenticateGame($team->captain);
        app(SessionService::class)->execute(
            $team->captain,
            'bindDevice',
            ['device_id' => $device->public_id],
            $session->public_id,
            requestDevice: $device,
        );
        $player = GameSessionPlayer::query()
            ->where('game_session_id', $session->id)
            ->where('user_id', $team->captain->id)
            ->firstOrFail();
        $this->assertSame('ACTIVE', $team->captain->status);
        $this->assertSame('ACTIVE', $session->organization->status);
        $this->assertSame('REGISTRATION', $session->status);
        $this->assertSame($device->id, $player->active_device_id);
        $sessionId = $session->public_id;

        $this->postJson('/broadcasting/auth', [
            'socket_id' => '123.456',
            'channel_name' => "private-nexo.session.{$sessionId}",
        ])->assertOk()->assertJsonStructure(['auth']);

        $this->postJson('/broadcasting/auth', [
            'socket_id' => '123.456',
            'channel_name' => "private-nexo.session.{$sessionId}.team.{$team->public_id}",
        ])->assertOk()->assertJsonStructure(['auth']);

        $this->assertNotNull($device->fresh());
    }

    public function test_player_cannot_authorize_another_teams_private_channel(): void
    {
        $this->adapters();
        [, , $session] = $this->sessionFixture();
        $team = $this->registerFixture($session);
        $otherTeam = $this->registerFixture($session);
        $this->authenticateGame($otherTeam->captain);

        $this->postJson('/broadcasting/auth', [
            'socket_id' => '123.456',
            'channel_name' => "private-nexo.session.{$session->public_id}.team.{$team->public_id}",
        ])->assertForbidden();
    }

    public function test_authenticated_team_receives_a_real_outbox_event_over_private_websocket(): void
    {
        $this->adapters();
        [, , $session] = $this->sessionFixture();
        $team = $this->registerFixture($session);
        $device = $this->authenticateGame($team->captain);
        app(SessionService::class)->execute(
            $team->captain,
            'bindDevice',
            ['device_id' => $device->public_id],
            $session->public_id,
            requestDevice: $device,
        );

        $socket = $this->openReverbSocket();
        $stream = 'test:{outbox}:'.Str::uuid();
        config(['outbox.stream' => $stream]);

        try {
            $connection = $this->readUntilEvent($socket, 'pusher:connection_established');
            $connectionData = json_decode($connection['data'], true, 512, JSON_THROW_ON_ERROR);
            $socketId = $connectionData['socket_id'];
            $channel = "private-nexo.session.{$session->public_id}.team.{$team->public_id}";
            $auth = $this->postJson('/broadcasting/auth', [
                'socket_id' => $socketId,
                'channel_name' => $channel,
            ])->assertOk()->json('auth');

            $this->sendWebSocketText($socket, json_encode([
                'event' => 'pusher:subscribe',
                'data' => ['auth' => $auth, 'channel' => $channel],
            ], JSON_THROW_ON_ERROR));
            $this->readUntilEvent($socket, 'pusher_internal:subscription_succeeded');

            $eventId = app(OutboxService::class)->record(
                'score.team_changed.v1',
                'game_session',
                $session->public_id,
                (string) Str::uuid(),
                ['session_id' => $session->public_id, 'team_id' => $team->public_id, 'score' => 17],
            );
            app(OutboxPublisher::class)->publish(
                DB::table('outbox_events')->where('event_id', $eventId)->sole(),
            );

            $event = $this->readUntilEvent($socket, 'nexo.realtime');
            $payload = json_decode($event['data'], true, 512, JSON_THROW_ON_ERROR);
            $this->assertSame('score.team_changed.v1', $payload['topic']);
            $this->assertSame($team->public_id, $payload['payload']['team_id']);
        } finally {
            if (is_resource($socket)) {
                fclose($socket);
            }
            Redis::connection()->del($stream, $stream.':published');
        }
    }

    /** @return resource */
    private function openReverbSocket(): mixed
    {
        $host = (string) config('broadcasting.connections.reverb.options.host');
        $port = (int) config('broadcasting.connections.reverb.options.port');
        $key = (string) config('broadcasting.connections.reverb.key');
        $socket = stream_socket_client("tcp://{$host}:{$port}", $errorCode, $error, 5);
        $this->assertNotFalse($socket, "Unable to connect to isolated Reverb: {$error}");
        stream_set_timeout($socket, 10);
        $request = 'GET /app/'.rawurlencode($key)."?protocol=7&client=php-test&version=1.0&flash=false HTTP/1.1\r\n".
            "Host: {$host}:{$port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n".
            'Sec-WebSocket-Key: '.base64_encode(random_bytes(16))."\r\nSec-WebSocket-Version: 13\r\n".
            "Origin: http://localhost\r\n\r\n";
        fwrite($socket, $request);
        $status = fgets($socket);
        $this->assertIsString($status);
        $this->assertStringContainsString('101', $status);
        while (($header = fgets($socket)) !== false && trim($header) !== '') {
        }

        return $socket;
    }

    /** @return array<string, mixed> */
    private function readUntilEvent(mixed $socket, string $eventName): array
    {
        for ($attempt = 0; $attempt < 20; $attempt++) {
            $message = $this->readWebSocketMessage($socket);
            if ($message['opcode'] === 9) {
                $this->sendWebSocketFrame($socket, 10, $message['payload']);

                continue;
            }
            if ($message['opcode'] !== 1) {
                continue;
            }
            $decoded = json_decode($message['payload'], true, 512, JSON_THROW_ON_ERROR);
            if (($decoded['event'] ?? null) === $eventName) {
                return $decoded;
            }
        }

        $this->fail("WebSocket event {$eventName} was not received.");
    }

    /** @return array{opcode:int,payload:string} */
    private function readWebSocketMessage(mixed $socket): array
    {
        $header = $this->readSocketBytes($socket, 2);
        $opcode = ord($header[0]) & 0x0F;
        $length = ord($header[1]) & 0x7F;
        if ($length === 126) {
            $length = unpack('nlength', $this->readSocketBytes($socket, 2))['length'];
        } elseif ($length === 127) {
            $length = unpack('Jlength', $this->readSocketBytes($socket, 8))['length'];
        }
        $masked = (ord($header[1]) & 0x80) !== 0;
        $mask = $masked ? $this->readSocketBytes($socket, 4) : '';
        $payload = $this->readSocketBytes($socket, $length);
        if ($masked) {
            for ($index = 0; $index < $length; $index++) {
                $payload[$index] = $payload[$index] ^ $mask[$index % 4];
            }
        }

        return ['opcode' => $opcode, 'payload' => $payload];
    }

    private function sendWebSocketText(mixed $socket, string $payload): void
    {
        $this->sendWebSocketFrame($socket, 1, $payload);
    }

    private function sendWebSocketFrame(mixed $socket, int $opcode, string $payload): void
    {
        $length = strlen($payload);
        $mask = random_bytes(4);
        $header = chr(0x80 | $opcode);
        if ($length <= 125) {
            $header .= chr(0x80 | $length);
        } elseif ($length <= 65535) {
            $header .= chr(0x80 | 126).pack('n', $length);
        } else {
            $header .= chr(0x80 | 127).pack('J', $length);
        }
        $maskedPayload = '';
        for ($index = 0; $index < $length; $index++) {
            $maskedPayload .= $payload[$index] ^ $mask[$index % 4];
        }
        fwrite($socket, $header.$mask.$maskedPayload);
    }

    private function readSocketBytes(mixed $socket, int $length): string
    {
        $buffer = '';
        while (strlen($buffer) < $length) {
            $chunk = fread($socket, $length - strlen($buffer));
            $this->assertNotFalse($chunk);
            $this->assertNotSame('', $chunk, 'Unexpected end of WebSocket stream.');
            $buffer .= $chunk;
        }

        return $buffer;
    }
}
