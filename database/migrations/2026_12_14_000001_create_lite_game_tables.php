<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('lite_games', function (Blueprint $table): void {
            $table->id();
            $table->uuid('public_id')->unique();
            $table->string('title');
            $table->text('description')->nullable();
            $table->string('status', 16)->default('DRAFT')->index();
            $table->foreignId('created_by')->constrained('users')->restrictOnDelete();
            $table->timestampTz('published_at')->nullable();
            $table->timestampsTz();
        });

        Schema::create('lite_missions', function (Blueprint $table): void {
            $table->id();
            $table->uuid('public_id')->unique();
            $table->foreignId('lite_game_id')->constrained('lite_games')->cascadeOnDelete();
            $table->unsignedInteger('position');
            $table->string('type', 16);
            $table->string('title');
            $table->text('prompt');
            $table->jsonb('options')->nullable();
            $table->text('answer')->nullable();
            $table->text('guide')->nullable();
            $table->decimal('latitude', 10, 7)->nullable();
            $table->decimal('longitude', 10, 7)->nullable();
            $table->unsignedInteger('radius_meters')->nullable();
            $table->unsignedInteger('points')->default(100);
            $table->timestampsTz();
            $table->unique(['lite_game_id', 'position']);
        });

        Schema::create('lite_teams', function (Blueprint $table): void {
            $table->id();
            $table->uuid('public_id')->unique();
            $table->string('name');
            $table->string('invite_code_hash', 64)->unique();
            $table->foreignId('captain_user_id')->constrained('users')->restrictOnDelete();
            $table->timestampsTz();
        });

        Schema::create('lite_team_members', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('lite_team_id')->constrained('lite_teams')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->timestampsTz();
            $table->unique(['lite_team_id', 'user_id']);
        });

        Schema::create('lite_sessions', function (Blueprint $table): void {
            $table->id();
            $table->uuid('public_id')->unique();
            $table->foreignId('lite_game_id')->constrained('lite_games')->restrictOnDelete();
            $table->foreignId('lite_team_id')->nullable()->constrained('lite_teams')->restrictOnDelete();
            $table->foreignId('started_by')->constrained('users')->restrictOnDelete();
            $table->foreignId('current_mission_id')->nullable()->constrained('lite_missions')->restrictOnDelete();
            $table->string('status', 16)->default('ACTIVE')->index();
            $table->unsignedInteger('score')->default(0);
            $table->timestampTz('started_at');
            $table->timestampTz('completed_at')->nullable();
            $table->timestampsTz();
        });

        Schema::create('lite_progress', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('lite_session_id')->constrained('lite_sessions')->cascadeOnDelete();
            $table->foreignId('lite_mission_id')->constrained('lite_missions')->restrictOnDelete();
            $table->foreignId('user_id')->constrained('users')->restrictOnDelete();
            $table->jsonb('submission')->nullable();
            $table->unsignedInteger('points')->default(0);
            $table->boolean('hint_used')->default(false);
            $table->timestampTz('answered_at');
            $table->unique(['lite_session_id', 'lite_mission_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('lite_progress');
        Schema::dropIfExists('lite_sessions');
        Schema::dropIfExists('lite_team_members');
        Schema::dropIfExists('lite_teams');
        Schema::dropIfExists('lite_missions');
        Schema::dropIfExists('lite_games');
    }
};
