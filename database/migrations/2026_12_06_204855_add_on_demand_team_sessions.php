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
        DB::statement("ALTER TABLE games ALTER COLUMN start_mode SET DEFAULT 'ON_DEMAND'");
        DB::statement('ALTER TABLE games ALTER COLUMN min_team_members SET DEFAULT 1');
        DB::statement('ALTER TABLE games DROP CONSTRAINT games_start_mode_check');
        DB::statement("ALTER TABLE games ADD CONSTRAINT games_start_mode_check CHECK (start_mode IN ('MANUAL', 'SCHEDULED', 'ON_DEMAND'))");

        Schema::table('game_sessions', function (Blueprint $table): void {
            $table->foreignId('on_demand_team_id')->nullable()->constrained('teams')->restrictOnDelete();
        });
        DB::statement("CREATE UNIQUE INDEX game_sessions_on_demand_team_active_unique ON game_sessions (game_id, on_demand_team_id) WHERE on_demand_team_id IS NOT NULL AND status NOT IN ('FINISHED', 'CANCELLED')");
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        DB::statement('DROP INDEX IF EXISTS game_sessions_on_demand_team_active_unique');
        Schema::table('game_sessions', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('on_demand_team_id');
        });
        DB::statement('ALTER TABLE games DROP CONSTRAINT games_start_mode_check');
        DB::statement("ALTER TABLE games ADD CONSTRAINT games_start_mode_check CHECK (start_mode IN ('MANUAL', 'SCHEDULED'))");
        DB::statement("ALTER TABLE games ALTER COLUMN start_mode SET DEFAULT 'MANUAL'");
        DB::statement('ALTER TABLE games ALTER COLUMN min_team_members SET DEFAULT 4');
    }
};
