<?php

namespace Tests\Feature;

use App\Events\OutboxEventBroadcasted;
use App\Services\Outbox\OutboxDispatcher;
use App\Services\Outbox\OutboxPublisher;
use App\Services\Outbox\OutboxService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Broadcast;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Redis;
use Illuminate\Support\Str;
use Mockery;
use Tests\TestCase;

class OutboxDispatcherTest extends TestCase
{
    use RefreshDatabase;

    public function test_pending_event_is_delivered_once_and_retained_after_duplicate_dispatch(): void
    {
        $stream = 'test:{outbox}:'.Str::uuid();
        config(['outbox.stream' => $stream]);
        try {
            $id = app(OutboxService::class)->record('runtime.node_completed.v1', 'runtime', 'node', (string) Str::uuid(), ['accepted' => true]);
            $this->assertDatabaseHas('outbox_events', ['event_id' => $id, 'status' => 'pending', 'published_at' => null]);
            $this->assertSame(0, Redis::connection()->xlen($stream));

            $this->assertSame(['published' => 1, 'failed' => 0], app(OutboxDispatcher::class)->dispatch());
            $this->assertSame(['published' => 0, 'failed' => 0], app(OutboxDispatcher::class)->dispatch());
            app(OutboxPublisher::class)->publish(DB::table('outbox_events')->where('event_id', $id)->sole());

            $this->assertSame(1, Redis::connection()->xlen($stream));
            $this->assertDatabaseHas('outbox_events', ['event_id' => $id, 'status' => 'published', 'attempts' => 1]);
            $this->assertNotNull(DB::table('outbox_events')->where('event_id', $id)->value('published_at'));
        } finally {
            Redis::connection()->del($stream, $stream.':published');
        }
    }

    public function test_delivery_before_ack_failure_retries_without_duplicate_publication(): void
    {
        $this->freezeTime();
        $stream = 'test:{outbox}:'.Str::uuid();
        config(['outbox.stream' => $stream]);
        try {
            $id = app(OutboxService::class)->record('runtime.node_completed.v1', 'runtime', 'node', (string) Str::uuid(), ['accepted' => true]);
            $publisher = new class extends OutboxPublisher
            {
                public function publish(object $event): void
                {
                    parent::publish($event);
                    throw new \RuntimeException('Simulated lost acknowledgement');
                }
            };

            $this->assertSame(['published' => 0, 'failed' => 1], (new OutboxDispatcher($publisher))->dispatch());

            $this->assertSame(1, Redis::connection()->xlen($stream));
            $this->assertDatabaseHas('outbox_events', ['event_id' => $id, 'status' => 'failed', 'attempts' => 1, 'published_at' => null, 'last_error' => \RuntimeException::class]);
            $this->assertSame(['published' => 0, 'failed' => 0], app(OutboxDispatcher::class)->dispatch());
            $this->travel(5)->seconds();

            $this->assertSame(['published' => 1, 'failed' => 0], app(OutboxDispatcher::class)->dispatch());

            $this->assertSame(1, Redis::connection()->xlen($stream));
            $this->assertDatabaseHas('outbox_events', ['event_id' => $id, 'status' => 'published', 'attempts' => 2, 'last_error' => null]);
        } finally {
            Redis::connection()->del($stream, $stream.':published');
        }
    }

    public function test_outbox_publishes_gameplay_topics_to_authorized_private_channels(): void
    {
        $stream = 'test:{outbox}:'.Str::uuid();
        $sessionId = (string) Str::uuid();
        $teamId = (string) Str::uuid();
        $topics = [
            'score.team_changed.v1',
            'hint.default_consumed.v1',
            'runtime.mission_changed.v1',
            'game_session.started.v1',
        ];
        config([
            'outbox.stream' => $stream,
            'nexo-realtime.enabled' => true,
            'nexo-realtime.allowed_topics' => [
                'score.team_changed.v1',
                'hint.default_consumed.v1',
                'runtime.',
                'game_session.started.v1',
            ],
        ]);
        $broadcasted = [];
        Broadcast::shouldReceive('event')
            ->times(count($topics))
            ->with(Mockery::type(OutboxEventBroadcasted::class))
            ->andReturnUsing(function (OutboxEventBroadcasted $event) use (&$broadcasted): void {
                $broadcasted[] = $event;
            });

        try {
            foreach ($topics as $topic) {
                $eventId = app(OutboxService::class)->record(
                    $topic,
                    'game_session',
                    $sessionId,
                    (string) Str::uuid(),
                    ['session_id' => $sessionId, 'team_id' => $teamId],
                );
                app(OutboxPublisher::class)->publish(
                    DB::table('outbox_events')->where('event_id', $eventId)->sole(),
                );
            }
            $unrelatedId = app(OutboxService::class)->record(
                'internal.audit_only.v1',
                'game_session',
                $sessionId,
                (string) Str::uuid(),
                ['session_id' => $sessionId, 'team_id' => $teamId],
            );
            app(OutboxPublisher::class)->publish(
                DB::table('outbox_events')->where('event_id', $unrelatedId)->sole(),
            );

            $this->assertSame($topics, array_map(fn (OutboxEventBroadcasted $event): string => $event->topic, $broadcasted));
            foreach ($broadcasted as $event) {
                $this->assertSame('nexo.realtime', $event->broadcastAs());
                $this->assertSame('private-nexo.session.'.$sessionId.'.team.'.$teamId, $event->broadcastOn()[0]->name);
            }
            $this->assertSame(count($topics) + 1, Redis::connection()->xlen($stream));
        } finally {
            Redis::connection()->del($stream, $stream.':published');
        }
    }
}
