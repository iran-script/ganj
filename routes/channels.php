<?php

use Illuminate\Support\Facades\Broadcast;

Broadcast::channel('private-user.{userId}', function ($user, string $userId): bool {
    return (string) $user->getAuthIdentifier() === $userId;
});

Broadcast::channel('nexo.session.{sessionId}.team.{teamId}', function ($user, string $sessionId, string $teamId): bool {
    if (! config('nexo-realtime.enabled', false) || ! $user instanceof \App\Models\User
        || $user->status !== \App\Enums\UserStatus::Active->value
        || ! \Illuminate\Support\Str::isUuid($sessionId) || ! \Illuminate\Support\Str::isUuid($teamId)) {
        return false;
    }

    $player = \App\Models\GameSessionPlayer::query()
        ->where('user_id', $user->id)
        ->whereNotIn('participation_status', ['REMOVED', 'DISQUALIFIED'])
        ->whereIn('game_session_id', \App\Models\GameSession::query()
            ->select('id')->where('public_id', $sessionId)
            ->whereIn('status', ['REGISTRATION', 'READY', 'RUNNING', 'PAUSED', 'FINISHED'])
            ->whereHas('organization', fn ($query) => $query->where('status', 'ACTIVE')))
        ->whereIn('game_session_team_id', \App\Models\GameSessionTeam::query()
            ->select('id')->whereHas('team', fn ($query) => $query->where('public_id', $teamId)))
        ->first();

    if (! $player) {
        return false;
    }

    $session = \App\Models\GameSession::find($player->game_session_id);
    $token = $user->currentAccessToken();
    $device = $user->devices()->whereKey($token?->user_device_id)->whereNull('revoked_at')->first();

    return $session !== null && $device !== null
        && (! $session->gameRules()['require_device_binding'] || $player->active_device_id === $device->id);
});
