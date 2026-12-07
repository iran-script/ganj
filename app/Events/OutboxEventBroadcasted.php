<?php

namespace App\Events;

use Illuminate\Broadcasting\PrivateChannel;
use Illuminate\Contracts\Broadcasting\ShouldBroadcastNow;
use Illuminate\Foundation\Events\Dispatchable;
use Illuminate\Queue\SerializesModels;

class OutboxEventBroadcasted implements ShouldBroadcastNow
{
    use Dispatchable, SerializesModels;

    public function __construct(public string $topic, public array $payload) {}

    public function broadcastOn(): array
    {
        $sessionId = $this->payload['session_id'] ?? $this->payload['data']['session_id'] ?? null;
        $teamId = $this->payload['team_id'] ?? $this->payload['data']['team_id'] ?? null;
        if (! is_string($sessionId)) {
            return [];
        }

        $channel = 'nexo.session.'.$sessionId;
        if (is_string($teamId) && $teamId !== '') {
            $channel .= '.team.'.$teamId;
        }

        return [new PrivateChannel($channel)];
    }

    public function broadcastAs(): string
    {
        return config('nexo-realtime.event_name', 'nexo.realtime');
    }

    public function broadcastWith(): array
    {
        return ['topic' => $this->topic, 'payload' => $this->payload];
    }
}
