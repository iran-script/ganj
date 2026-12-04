<?php

namespace Tests\Feature;

use App\Models\Game;
use App\Models\GameSession;
use App\Models\GameSessionTeam;
use App\Models\Team;
use App\Models\TeamMember;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\GameSessionFixtures;
use Tests\TestCase;

class GameRoomApiTest extends TestCase
{
    use GameSessionFixtures,RefreshDatabase;

    public function test_captain_can_create_room_and_retry_with_same_idempotency_key(): void
    {
        $game = Game::factory()->create();
        $team = $this->eligibleTeam();
        $this->authenticateGame($team->captain);

        $payload = ['name' => 'تیم‌های شهر', 'team_id' => $team->public_id];
        $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', $payload, ['Idempotency-Key' => 'room-create-001'])
            ->assertCreated()->assertJsonPath('data.status', 'OPEN')->assertJsonPath('data.team_count', 1);
        $roomId = $this->getJson('/api/v1/games/'.$game->public_id.'/rooms')->assertOk()->json('data.0.id');

        $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', $payload, ['Idempotency-Key' => 'room-create-001'])
            ->assertCreated()->assertJsonPath('data.id', $roomId);
        $this->assertDatabaseCount('game_rooms', 1);
        $this->assertDatabaseCount('game_room_teams', 1);
    }

    public function test_only_captains_can_create_rooms_and_joining_respects_room_capacity(): void
    {
        $game = Game::factory()->create();
        $ownerTeam = $this->eligibleTeam();
        $this->authenticateGame($ownerTeam->captain);
        $room = $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', [
            'name' => 'اتاق مرکزی', 'team_id' => $ownerTeam->public_id,
        ], ['Idempotency-Key' => 'room-create-002'])->assertCreated()->json('data');

        $anotherTeam = $this->eligibleTeam();
        $this->authenticateGame($anotherTeam->captain);
        $this->postJson('/api/v1/rooms/'.$room['id'].'/teams', ['team_id' => $anotherTeam->public_id], ['Idempotency-Key' => 'room-join-002'])
            ->assertOk()->assertJsonPath('data.team_count', 2);

        foreach (range(3, 5) as $number) {
            $team = $this->eligibleTeam();
            $this->authenticateGame($team->captain);
            $this->postJson('/api/v1/rooms/'.$room['id'].'/teams', ['team_id' => $team->public_id], ['Idempotency-Key' => 'room-join-'.$number])
                ->assertOk()->assertJsonPath('data.team_count', $number);
        }
        $sixthTeam = $this->eligibleTeam();
        $this->authenticateGame($sixthTeam->captain);
        $this->postJson('/api/v1/rooms/'.$room['id'].'/teams', ['team_id' => $sixthTeam->public_id], ['Idempotency-Key' => 'room-at-capacity'])
            ->assertConflict();

        $ordinaryMember = $anotherTeam->activeMembers()->where('user_id', '!=', $anotherTeam->captain_user_id)->firstOrFail()->user;
        $this->authenticateGame($ordinaryMember);
        $this->postJson('/api/v1/rooms/'.$room['id'].'/teams', ['team_id' => $anotherTeam->public_id], ['Idempotency-Key' => 'room-join-denied'])
            ->assertForbidden();
    }

    public function test_room_rejects_unknown_fields_and_ineligible_teams(): void
    {
        $game = Game::factory()->create();
        $team = Team::factory()->create();
        $this->authenticateGame($team->captain);

        $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', [
            'name' => 'تیم کوچک', 'team_id' => $team->public_id,
        ], ['Idempotency-Key' => 'room-ineligible'])->assertConflict();
        $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', [
            'name' => 'اتاق', 'team_id' => $team->public_id, 'status' => 'RUNNING',
        ], ['Idempotency-Key' => 'room-unknown'])->assertUnprocessable();
    }

    public function test_room_returns_the_matching_session_id_to_team_members(): void
    {
        $game = Game::factory()->create();
        $team = $this->eligibleTeam();
        $this->authenticateGame($team->captain);

        $roomId = $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', [
            'name' => 'اتاق بازی', 'team_id' => $team->public_id,
        ], ['Idempotency-Key' => 'room-matching-session'])->assertCreated()->json('data.id');
        $session = GameSession::factory()->create(['game_id' => $game->id, 'status' => 'READY']);
        GameSessionTeam::factory()->create(['game_session_id' => $session->id, 'team_id' => $team->id]);

        $this->getJson('/api/v1/rooms/'.$roomId)->assertOk()
            ->assertJsonPath('data.session_status', 'READY')
            ->assertJsonPath('data.session_id', $session->public_id);

        $this->authenticateGame($this->eligibleTeam()->captain);
        $this->getJson('/api/v1/rooms/'.$roomId)->assertOk()
            ->assertJsonPath('data.session_status', 'READY')
            ->assertJsonPath('data.session_id', null);
    }

    public function test_room_invite_only_joins_a_team_in_that_room(): void
    {
        $game = Game::factory()->create();
        $roomTeam = $this->eligibleTeam();
        $outsideTeam = $this->eligibleTeam();
        $this->authenticateGame($roomTeam->captain);
        $room = $this->postJson('/api/v1/games/'.$game->public_id.'/rooms', [
            'name' => 'اتاق میدان', 'team_id' => $roomTeam->public_id,
        ], ['Idempotency-Key' => 'room-invite-scope'])->assertCreated()->json('data.id');
        $roomCode = $this->postJson('/api/v1/teams/'.$roomTeam->public_id.'/invites')
            ->assertCreated()->json('data.invite_code');
        $this->authenticateGame($outsideTeam->captain);
        $outsideCode = $this->postJson('/api/v1/teams/'.$outsideTeam->public_id.'/invites')
            ->assertCreated()->json('data.invite_code');

        $player = User::factory()->create();
        $this->authenticateGame($player);
        $this->postJson('/api/v1/teams/join', ['invite_code' => $outsideCode, 'room_id' => $room])
            ->assertConflict()->assertJsonPath('error.code', 'ROOM_INVITE_NOT_APPLICABLE');
        $this->assertDatabaseMissing('team_members', ['team_id' => $outsideTeam->id, 'user_id' => $player->id]);
        $this->postJson('/api/v1/teams/join', ['invite_code' => $roomCode, 'room_id' => $room])
            ->assertOk()->assertJsonPath('data.id', $roomTeam->public_id);
    }

    public function test_sessions_can_be_listed_for_one_game(): void
    {
        $selected = GameSession::factory()->create(['status' => 'REGISTRATION']);
        $other = GameSession::factory()->create(['status' => 'REGISTRATION']);
        $this->authenticateGame(User::factory()->create());

        $this->getJson('/api/v1/games/'.$selected->game->public_id.'/sessions')
            ->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.id', $selected->public_id)
            ->assertJsonMissing(['id' => $other->public_id]);
    }

    private function eligibleTeam(): Team
    {
        $team = Team::factory()->create();
        TeamMember::factory()->count(3)->create(['team_id' => $team->id]);

        return $team->fresh();
    }
}
