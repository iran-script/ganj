<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Contracts\Database\Query\Builder;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Gate;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

class LiteGameController extends Controller
{
    public function games(): JsonResponse
    {
        $games = DB::table('lite_games')->where('status', 'PUBLISHED')->orderByDesc('published_at')->get();

        return response()->json(['data' => $games->map(fn (object $game): array => $this->gameProfile($game))->values()]);
    }

    public function game(string $gameId): JsonResponse
    {
        $game = $this->gameQuery($gameId)->where('status', 'PUBLISHED')->firstOrFail();

        return response()->json(['data' => $this->gameProfile($game, true)]);
    }

    public function leaderboard(string $gameId): JsonResponse
    {
        $game = $this->gameQuery($gameId)->where('status', 'PUBLISHED')->firstOrFail();
        $rows = DB::table('lite_sessions')->join('lite_teams', 'lite_teams.id', '=', 'lite_sessions.lite_team_id')
            ->where('lite_sessions.lite_game_id', $game->id)->where('lite_sessions.status', 'COMPLETED')
            ->orderByDesc('lite_sessions.score')->orderBy('lite_sessions.completed_at')->limit(100)
            ->get(['lite_sessions.public_id as session_id', 'lite_teams.public_id as team_id', 'lite_teams.name as team_name', 'lite_sessions.score', 'lite_sessions.completed_at']);

        return response()->json(['data' => $rows]);
    }

    public function createTeam(Request $request): JsonResponse
    {
        $input = $request->validate(['name' => ['required', 'string', 'min:2', 'max:80']]);
        $code = strtoupper(Str::random(6));
        $teamId = DB::table('lite_teams')->insertGetId(['public_id' => (string) Str::uuid(), 'name' => $input['name'], 'invite_code_hash' => hash('sha256', $code), 'captain_user_id' => $request->user()->id, 'created_at' => now(), 'updated_at' => now()]);
        DB::table('lite_team_members')->insert(['lite_team_id' => $teamId, 'user_id' => $request->user()->id, 'created_at' => now(), 'updated_at' => now()]);

        return response()->json(['data' => $this->teamProfile($teamId, $code)], 201);
    }

    public function joinTeam(Request $request): JsonResponse
    {
        $input = $request->validate(['invite_code' => ['required', 'string', 'size:6']]);
        $team = DB::table('lite_teams')->where('invite_code_hash', hash('sha256', strtoupper($input['invite_code'])))->firstOrFail();
        DB::table('lite_team_members')->insertOrIgnore(['lite_team_id' => $team->id, 'user_id' => $request->user()->id, 'created_at' => now(), 'updated_at' => now()]);

        return response()->json(['data' => $this->teamProfile($team->id)]);
    }

    public function teams(Request $request): JsonResponse
    {
        $ids = DB::table('lite_team_members')->where('user_id', $request->user()->id)->pluck('lite_team_id');

        return response()->json(['data' => $ids->map(fn (int $id): array => $this->teamProfile($id))->values()]);
    }

    public function start(Request $request, string $gameId): JsonResponse
    {
        $input = $request->validate(['team_id' => ['nullable', 'uuid']]);

        return response()->json(['data' => DB::transaction(function () use ($request, $gameId, $input): array {
            $game = $this->gameQuery($gameId)->where('status', 'PUBLISHED')->lockForUpdate()->firstOrFail();
            $team = null;
            if (! empty($input['team_id'])) {
                $team = DB::table('lite_teams')->where('public_id', $input['team_id'])->where('captain_user_id', $request->user()->id)->firstOrFail();
            }
            if (! $team) {
                $team = DB::table('lite_teams')->where('captain_user_id', $request->user()->id)->where('name', 'تک‌نفره')->first();
                if (! $team) {
                    $teamId = DB::table('lite_teams')->insertGetId(['public_id' => (string) Str::uuid(), 'name' => 'تک‌نفره', 'invite_code_hash' => hash('sha256', Str::uuid()), 'captain_user_id' => $request->user()->id, 'created_at' => now(), 'updated_at' => now()]);
                    DB::table('lite_team_members')->insert(['lite_team_id' => $teamId, 'user_id' => $request->user()->id, 'created_at' => now(), 'updated_at' => now()]);
                    $team = DB::table('lite_teams')->where('id', $teamId)->first();
                }
            }
            $existing = DB::table('lite_sessions')->where('lite_game_id', $game->id)->where('lite_team_id', $team->id)->where('status', 'ACTIVE')->lockForUpdate()->first();
            if ($existing) {
                return $this->sessionProfile($existing->id, $request->user());
            }
            $mission = DB::table('lite_missions')->where('lite_game_id', $game->id)->orderBy('position')->firstOrFail();
            $sessionId = DB::table('lite_sessions')->insertGetId(['public_id' => (string) Str::uuid(), 'lite_game_id' => $game->id, 'lite_team_id' => $team->id, 'started_by' => $request->user()->id, 'current_mission_id' => $mission->id, 'status' => 'ACTIVE', 'started_at' => now(), 'created_at' => now(), 'updated_at' => now()]);

            return $this->sessionProfile($sessionId, $request->user());
        })], 201);
    }

    public function state(Request $request, string $sessionId): JsonResponse
    {
        return response()->json(['data' => $this->sessionProfile($this->sessionQuery($sessionId, $request->user())->firstOrFail()->id, $request->user())]);
    }

    public function hint(Request $request, string $sessionId): JsonResponse
    {
        return response()->json(['data' => DB::transaction(function () use ($request, $sessionId): array {
            $session = $this->sessionQuery($sessionId, $request->user())->lockForUpdate()->firstOrFail();
            $mission = DB::table('lite_missions')->where('id', $session->current_mission_id)->firstOrFail();
            $hint = DB::table('lite_hint_usages')->where('lite_session_id', $session->id)->where('lite_mission_id', $mission->id)->first();
            if (! $hint) {
                DB::table('lite_hint_usages')->insert(['lite_session_id' => $session->id, 'lite_mission_id' => $mission->id, 'user_id' => $request->user()->id, 'penalty' => $mission->hint_penalty, 'used_at' => now()]);
                $hint = (object) ['penalty' => $mission->hint_penalty];
            }

            return ['mission_id' => $mission->public_id, 'guide' => $mission->guide, 'hint_used' => true, 'penalty' => $hint->penalty];
        })]);
    }

    public function submit(Request $request, string $sessionId): JsonResponse
    {
        $input = $request->validate(['answer' => ['nullable'], 'latitude' => ['nullable', 'numeric'], 'longitude' => ['nullable', 'numeric']]);

        return response()->json(['data' => DB::transaction(function () use ($request, $sessionId, $input): array {
            $session = $this->sessionQuery($sessionId, $request->user())->lockForUpdate()->firstOrFail();
            if ($session->status !== 'ACTIVE') {
                throw ValidationException::withMessages(['session' => 'این بازی به پایان رسیده است.']);
            }
            $mission = DB::table('lite_missions')->where('id', $session->current_mission_id)->lockForUpdate()->firstOrFail();
            if (! $this->answerIsCorrect($mission, $input)) {
                throw ValidationException::withMessages(['answer' => 'پاسخ درست نیست.']);
            }
            $hint = DB::table('lite_hint_usages')->where('lite_session_id', $session->id)->where('lite_mission_id', $mission->id)->first();
            $points = max(0, (int) $mission->points - (int) ($hint?->penalty ?? 0));
            DB::table('lite_progress')->insert(['lite_session_id' => $session->id, 'lite_mission_id' => $mission->id, 'user_id' => $request->user()->id, 'submission' => json_encode($input, JSON_THROW_ON_ERROR), 'points' => $points, 'answered_at' => now()]);
            $next = DB::table('lite_missions')->where('lite_game_id', $session->lite_game_id)->where('position', '>', $mission->position)->orderBy('position')->first();
            DB::table('lite_sessions')->where('id', $session->id)->update(['current_mission_id' => $next?->id, 'status' => $next ? 'ACTIVE' : 'COMPLETED', 'score' => $session->score + $points, 'completed_at' => $next ? null : now(), 'updated_at' => now()]);

            return $this->sessionProfile($session->id, $request->user());
        })]);
    }

    public function adminGames(Request $request): JsonResponse
    {
        Gate::forUser($request->user())->authorize('admin.players.manage');

        return response()->json(['data' => DB::table('lite_games')->orderByDesc('created_at')->get()->map(fn (object $game): array => $this->gameProfile($game, true, true))]);
    }

    public function adminSave(Request $request, ?string $gameId = null): JsonResponse
    {
        Gate::forUser($request->user())->authorize('admin.players.manage');
        $input = $request->validate(['title' => ['required', 'string', 'max:160'], 'description' => ['nullable', 'string'], 'status' => ['sometimes', 'in:DRAFT,PUBLISHED']]);
        if (($input['status'] ?? 'DRAFT') === 'PUBLISHED' && (! $gameId || ! DB::table('lite_missions')->where('lite_game_id', DB::table('lite_games')->where('public_id', $gameId)->value('id'))->exists())) {
            throw ValidationException::withMessages(['status' => 'برای انتشار حداقل یک مأموریت اضافه کنید.']);
        }
        if ($gameId) {
            DB::table('lite_games')->where('public_id', $gameId)->update(['title' => $input['title'], 'description' => $input['description'] ?? null, 'status' => $input['status'] ?? 'DRAFT', 'published_at' => ($input['status'] ?? 'DRAFT') === 'PUBLISHED' ? now() : null, 'updated_at' => now()]);
        } else {
            $gameId = (string) Str::uuid();
            DB::table('lite_games')->insert(['public_id' => $gameId, 'title' => $input['title'], 'description' => $input['description'] ?? null, 'status' => $input['status'] ?? 'DRAFT', 'created_by' => $request->user()->id, 'published_at' => ($input['status'] ?? 'DRAFT') === 'PUBLISHED' ? now() : null, 'created_at' => now(), 'updated_at' => now()]);
        }

        return response()->json(['data' => $this->gameQuery($gameId)->firstOrFail()], $gameId && $request->isMethod('post') ? 201 : 200);
    }

    public function adminMission(Request $request, string $gameId, ?string $missionId = null): JsonResponse
    {
        Gate::forUser($request->user())->authorize('admin.players.manage');
        $game = $this->gameQuery($gameId)->firstOrFail();
        $input = $request->validate(['position' => ['required', 'integer', 'min:1'], 'type' => ['required', 'in:QR,GPS,TEXT,CHOICE'], 'title' => ['required', 'string', 'max:160'], 'prompt' => ['required', 'string'], 'answer' => ['nullable', 'string'], 'guide' => ['nullable', 'string'], 'hint_penalty' => ['sometimes', 'integer', 'min:0'], 'options' => ['nullable', 'array'], 'latitude' => ['nullable', 'numeric', 'between:-90,90'], 'longitude' => ['nullable', 'numeric', 'between:-180,180'], 'radius_meters' => ['nullable', 'integer', 'min:1'], 'points' => ['required', 'integer', 'min:0']]);
        $input['options'] = isset($input['options']) ? json_encode($input['options'], JSON_THROW_ON_ERROR) : null;
        if ($missionId) {
            DB::table('lite_missions')->where('public_id', $missionId)->where('lite_game_id', $game->id)->update($input + ['updated_at' => now()]);
        } else {
            DB::table('lite_missions')->insert($input + ['public_id' => (string) Str::uuid(), 'lite_game_id' => $game->id, 'created_at' => now(), 'updated_at' => now()]);
        }

        return response()->json(['data' => $this->gameQuery($gameId)->firstOrFail()], $missionId ? 200 : 201);
    }

    private function gameQuery(string $id): Builder
    {
        return DB::table('lite_games')->where('public_id', $id);
    }

    private function sessionQuery(string $id, User $user): Builder
    {
        return DB::table('lite_sessions')->where('public_id', $id)->where(function ($query) use ($user): void {
            $query->where('started_by', $user->id)->orWhereIn('lite_team_id', DB::table('lite_team_members')->where('user_id', $user->id)->select('lite_team_id'));
        });
    }

    private function gameProfile(object $game, bool $withMissions = false, bool $manager = false): array
    {
        $data = ['id' => $game->public_id, 'title' => $game->title, 'description' => $game->description, 'status' => $game->status];
        if ($withMissions) {
            $data['missions'] = DB::table('lite_missions')->where('lite_game_id', $game->id)->orderBy('position')->get()->map(function (object $mission) use ($manager): array {
                if ($manager) {
                    return (array) $mission;
                }

                return ['id' => $mission->public_id, 'position' => $mission->position, 'type' => $mission->type, 'title' => $mission->title, 'prompt' => $mission->prompt, 'options' => json_decode($mission->options ?? 'null', true), 'guide_available' => $mission->guide !== null, 'points' => $mission->points, 'gps' => $mission->latitude !== null ? ['latitude' => $mission->latitude, 'longitude' => $mission->longitude, 'radius_meters' => $mission->radius_meters] : null];
            })->values();
        }

        return $data;
    }

    private function teamProfile(int $id, ?string $inviteCode = null): array
    {
        $team = DB::table('lite_teams')->where('id', $id)->first();

        return ['id' => $team->public_id, 'name' => $team->name, 'captain' => $team->captain_user_id, 'invite_code' => $inviteCode, 'members' => DB::table('lite_team_members')->where('lite_team_id', $id)->count()];
    }

    private function sessionProfile(int $id, User $user): array
    {
        $session = DB::table('lite_sessions')->where('id', $id)->first();
        $mission = $session->current_mission_id ? DB::table('lite_missions')->where('id', $session->current_mission_id)->first() : null;
        $total = DB::table('lite_missions')->where('lite_game_id', $session->lite_game_id)->count();
        $done = DB::table('lite_progress')->where('lite_session_id', $id)->count();

        return ['id' => $session->public_id, 'status' => $session->status, 'score' => $session->score, 'server_time' => now()->toISOString(), 'started_at' => $session->started_at, 'completed_at' => $session->completed_at, 'progress' => ['completed' => $done, 'total' => $total], 'mission' => $mission ? ['id' => $mission->public_id, 'type' => $mission->type, 'title' => $mission->title, 'prompt' => $mission->prompt, 'options' => json_decode($mission->options ?? 'null', true), 'guide_available' => $mission->guide !== null, 'points' => $mission->points, 'gps' => $mission->latitude ? ['latitude' => $mission->latitude, 'longitude' => $mission->longitude, 'radius_meters' => $mission->radius_meters] : null] : null];
    }

    private function answerIsCorrect(object $mission, array $input): bool
    {
        if ($mission->type === 'GPS') {
            if (! isset($input['latitude'], $input['longitude'], $mission->latitude, $mission->longitude)) {
                return false;
            }
            $distance = 6371000 * 2 * asin(sqrt(pow(sin(deg2rad($input['latitude'] - $mission->latitude) / 2), 2) + cos(deg2rad($mission->latitude)) * cos(deg2rad($input['latitude'])) * pow(sin(deg2rad($input['longitude'] - $mission->longitude) / 2), 2)));

            return $distance <= ($mission->radius_meters ?? 50);
        }
        $answer = $input['answer'] ?? null;
        if (is_array($answer)) {
            $answer = json_encode($answer, JSON_THROW_ON_ERROR);
        }

        return is_string($answer) && hash_equals(mb_strtolower(trim((string) $mission->answer)), mb_strtolower(trim($answer)));
    }
}
