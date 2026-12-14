<?php

namespace Tests\Feature;

use App\Models\Organization;
use App\Models\OrganizationMember;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\GameSessionFixtures;
use Tests\TestCase;

class LiteGameCycleTest extends TestCase
{
    use GameSessionFixtures, RefreshDatabase;

    public function test_admin_publishes_and_player_completes_a_real_lite_game_cycle(): void
    {
        $organization = Organization::factory()->create();
        $admin = User::factory()->create();
        OrganizationMember::factory()->administrator()->create(['organization_id' => $organization->id, 'user_id' => $admin->id]);
        $this->authenticateGame($admin);

        $game = $this->postJson('/api/v1/lite/admin/games', ['title' => 'مسیر آزمایشی Lite', 'description' => 'چرخه واقعی', 'status' => 'DRAFT'])
            ->assertCreated()->json('data');
        $gameId = $game['public_id'];

        $this->postJson('/api/v1/lite/admin/games/'.$gameId.'/missions', [
            'position' => 1, 'type' => 'TEXT', 'title' => 'دروازه اول', 'prompt' => 'کلمه چیست؟',
            'answer' => 'آبی', 'guide' => 'به رنگ آسمان فکر کن.', 'hint_penalty' => 25, 'points' => 100,
        ])->assertCreated();
        $this->postJson('/api/v1/lite/admin/games/'.$gameId.'/missions', [
            'position' => 2, 'type' => 'TEXT', 'title' => 'دروازه آخر', 'prompt' => 'عدد چیست؟',
            'answer' => '42', 'guide' => 'پاسخ معروف است.', 'points' => 100,
        ])->assertCreated();
        $this->patchJson('/api/v1/lite/admin/games/'.$gameId, ['title' => 'مسیر آزمایشی Lite', 'status' => 'PUBLISHED'])->assertOk();

        $started = $this->postJson('/api/v1/lite/games/'.$gameId.'/start')->assertCreated()->json('data');
        $this->postJson('/api/v1/lite/games/'.$gameId.'/start')->assertCreated()->assertJsonPath('data.id', $started['id']);
        $sessionId = $started['id'];
        $this->postJson('/api/v1/lite/sessions/'.$sessionId.'/hint')->assertOk();
        $this->postJson('/api/v1/lite/sessions/'.$sessionId.'/hint')->assertOk();
        $this->assertDatabaseCount('lite_hint_usages', 1);

        $this->postJson('/api/v1/lite/sessions/'.$sessionId.'/submit', ['answer' => 'آبی'])
            ->assertOk()->assertJsonPath('data.score', 75)->assertJsonPath('data.mission.title', 'دروازه آخر');
        $this->postJson('/api/v1/lite/sessions/'.$sessionId.'/submit', ['answer' => '42'])
            ->assertOk()->assertJsonPath('data.status', 'COMPLETED')->assertJsonPath('data.score', 175);
        $this->getJson('/api/v1/lite/games/'.$gameId.'/leaderboard')->assertOk()->assertJsonPath('data.0.score', 175);
    }
}
