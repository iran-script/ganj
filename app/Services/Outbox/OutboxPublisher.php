<?php

namespace App\Services\Outbox;

use App\Events\OutboxEventBroadcasted;
use Illuminate\Support\Facades\Broadcast;
use Illuminate\Support\Facades\Redis;

class OutboxPublisher
{
    /** Publish to the internal durable stream; consumers deduplicate the stable event_id. */
    public function publish(object $event): void
    {
        $stream = (string) config('outbox.stream', 'nexo:{outbox}:events');
        $script = <<<'LUA'
local previous = redis.call('HGET', KEYS[2], ARGV[1])
if previous then return previous end
local id = redis.call('XADD', KEYS[1], '*', 'event_id', ARGV[1], 'topic', ARGV[2], 'payload', ARGV[3])
redis.call('HSET', KEYS[2], ARGV[1], id)
return id
LUA;
        Redis::connection()->eval($script, 2, $stream, $stream.':published', $event->event_id, $event->topic, $event->payload);

        if (config('nexo-realtime.enabled', false)) {
            $payload = json_decode($event->payload, true, 512, JSON_THROW_ON_ERROR);
            $allowed = config('nexo-realtime.allowed_topics', []);
            $topicAllowed = collect($allowed)->contains(fn (string $prefix): bool => str_ends_with($prefix, '.')
                ? str_starts_with($event->topic, $prefix) : $event->topic === $prefix);
            if ($topicAllowed) {
                Broadcast::event(new OutboxEventBroadcasted($event->topic, $payload));
            }
        }
    }
}
