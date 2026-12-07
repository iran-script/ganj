<?php

use App\Enums\UserStatus;
use App\Models\GameSession;
use App\Models\GameSessionPlayer;
use App\Models\GameSessionTeam;
use App\Models\User;
use Illuminate\Support\Facades\Broadcast;
use Illuminate\Support\Str;

Broadcast::channel('private-user.{userId}', function ($user, string $userId): bool {
    return (string) $user->getAuthIdentifier() === $userId;
});

/**
 * A socket may join only the active device's assigned session/team.
 *
 * @return bool
 */
$canJoinSession = function (User $user, string $sessionId, ?string $teamId = null): bool {
    if (! config('nexo-realtime.enabled', false)
        || $user->status !== UserStatus::Active->value
        || ! Str::isUuid($sessionId)
        || ($teamId !== null && ! Str::isUuid($teamId))) {
        return false;
    }

    $player = GameSessionPlayer::query()
        ->where('user_id', $user->id)
        ->whereNotIn('participation_status', ['REMOVED', 'DISQUALIFIED'])
        ->whereIn('game_session_id', GameSession::query()
            ->select('id')->where('public_id', $sessionId)
            ->whereIn('status', ['REGISTRATION', 'READY', 'RUNNING', 'PAUSED', 'FINISHED'])
            ->whereHas('organization', fn ($query) => $query->where('status', 'ACTIVE')))
        ->when($teamId !== null, fn ($query) => $query->whereIn(
            'game_session_team_id',
            GameSessionTeam::query()
                ->select('id')
                ->whereHas('team', fn ($teamQuery) => $teamQuery->where('public_id', $teamId))
        ))
        ->first();

    if (! $player) {
        return false;
    }

    $session = GameSession::find($player->game_session_id);
    $token = $user->currentAccessToken();
    $device = $user->devices()->whereKey($token?->user_device_id)->whereNull('revoked_at')->first();

    return $session !== null && $device !== null
        && (! $session->gameRules()['require_device_binding'] || $player->active_device_id === $device->id);
};

Broadcast::channel('nexo.session.{sessionId}', $canJoinSession);
Broadcast::channel('nexo.session.{sessionId}.team.{teamId}', $canJoinSession);
