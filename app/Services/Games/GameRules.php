<?php

namespace App\Services\Games;

use App\Models\Game;
use App\Models\GameSession;
use Illuminate\Validation\ValidationException;

final class GameRules
{
    public const DEFAULTS = [
        'min_team_members' => 1,
        'max_team_members' => 8,
        'min_teams' => 1,
        'max_teams' => 5,
        'require_device_binding' => true,
        'require_player_readiness' => true,
        'start_mode' => 'ON_DEMAND',
    ];

    public const FIELDS = [
        'min_team_members',
        'max_team_members',
        'min_teams',
        'max_teams',
        'require_device_binding',
        'require_player_readiness',
        'start_mode',
    ];

    public static function forGame(Game $game): array
    {
        return [
            'min_team_members' => (int) ($game->min_team_members ?? self::DEFAULTS['min_team_members']),
            'max_team_members' => (int) ($game->max_team_members ?? self::DEFAULTS['max_team_members']),
            'min_teams' => (int) ($game->min_teams ?? self::DEFAULTS['min_teams']),
            'max_teams' => (int) ($game->max_teams ?? self::DEFAULTS['max_teams']),
            'require_device_binding' => (bool) ($game->require_device_binding ?? self::DEFAULTS['require_device_binding']),
            'require_player_readiness' => (bool) ($game->require_player_readiness ?? self::DEFAULTS['require_player_readiness']),
            'start_mode' => $game->start_mode ?? self::DEFAULTS['start_mode'],
        ];
    }

    public static function forSession(GameSession $session): array
    {
        if (in_array($session->status, ['DRAFT', 'REGISTRATION', 'READY'], true)) {
            return self::forGame($session->game()->firstOrFail());
        }

        $rules = $session->game_rules;
        if (! is_array($rules)) {
            return self::forGame($session->game()->firstOrFail());
        }

        return array_replace(self::DEFAULTS, array_intersect_key($rules, array_flip(self::FIELDS)));
    }

    public static function syncUnstartedSessions(Game $game): void
    {
        $rules = self::forGame($game);
        GameSession::query()
            ->where('game_id', $game->id)
            ->whereIn('status', ['DRAFT', 'REGISTRATION', 'READY'])
            ->update(['game_rules' => $rules, 'updated_at' => now()]);
    }

    public static function validate(array $rules): array
    {
        $minimumMembers = (int) $rules['min_team_members'];
        $maximumMembers = (int) $rules['max_team_members'];
        $minimumTeams = (int) $rules['min_teams'];
        $maximumTeams = (int) $rules['max_teams'];

        if ($minimumMembers < 1 || $maximumMembers < $minimumMembers) {
            throw ValidationException::withMessages(['max_team_members' => 'Team member limits are inconsistent.']);
        }
        if ($minimumTeams < 1 || $maximumTeams < $minimumTeams) {
            throw ValidationException::withMessages(['max_teams' => 'Team limits are inconsistent.']);
        }
        if ($rules['start_mode'] === 'ON_DEMAND' && $minimumTeams !== 1) {
            throw ValidationException::withMessages(['min_teams' => 'On-demand games require at least one team per independent Session.']);
        }

        return $rules;
    }
}
