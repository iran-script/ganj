<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::table('games', function (Blueprint $table): void {
            $table->unsignedSmallInteger('min_team_members')->default(4);
            $table->unsignedSmallInteger('max_team_members')->default(8);
            $table->unsignedSmallInteger('min_teams')->default(1);
            $table->unsignedSmallInteger('max_teams')->default(5);
            $table->boolean('require_device_binding')->default(true);
            $table->boolean('require_player_readiness')->default(true);
            $table->string('start_mode', 16)->default('MANUAL');
        });
        DB::statement('ALTER TABLE games ADD CONSTRAINT games_team_member_rules_check CHECK (min_team_members >= 1 AND max_team_members >= min_team_members)');
        DB::statement('ALTER TABLE games ADD CONSTRAINT games_team_count_rules_check CHECK (min_teams >= 1 AND max_teams >= min_teams)');
        DB::statement("ALTER TABLE games ADD CONSTRAINT games_start_mode_check CHECK (start_mode IN ('MANUAL', 'SCHEDULED'))");

        Schema::table('game_sessions', function (Blueprint $table): void {
            $table->jsonb('game_rules')->nullable();
        });
        DB::table('game_sessions')->whereNull('game_rules')->update([
            'game_rules' => json_encode([
                'min_team_members' => 4,
                'max_team_members' => 8,
                'min_teams' => 1,
                'max_teams' => 5,
                'require_device_binding' => true,
                'require_player_readiness' => true,
                'start_mode' => 'MANUAL',
            ], JSON_THROW_ON_ERROR),
        ]);
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::table('game_sessions', function (Blueprint $table): void {
            $table->dropColumn('game_rules');
        });
        DB::statement('ALTER TABLE games DROP CONSTRAINT games_team_member_rules_check');
        DB::statement('ALTER TABLE games DROP CONSTRAINT games_team_count_rules_check');
        DB::statement('ALTER TABLE games DROP CONSTRAINT games_start_mode_check');
        Schema::table('games', function (Blueprint $table): void {
            $table->dropColumn([
                'min_team_members',
                'max_team_members',
                'min_teams',
                'max_teams',
                'require_device_binding',
                'require_player_readiness',
                'start_mode',
            ]);
        });
    }
};
