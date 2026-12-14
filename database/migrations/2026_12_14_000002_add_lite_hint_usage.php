<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('lite_missions', function (Blueprint $table): void {
            $table->unsignedInteger('hint_penalty')->default(25)->after('guide');
        });

        Schema::create('lite_hint_usages', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('lite_session_id')->constrained('lite_sessions')->cascadeOnDelete();
            $table->foreignId('lite_mission_id')->constrained('lite_missions')->restrictOnDelete();
            $table->foreignId('user_id')->constrained('users')->restrictOnDelete();
            $table->unsignedInteger('penalty');
            $table->timestampTz('used_at');
            $table->unique(['lite_session_id', 'lite_mission_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('lite_hint_usages');
        Schema::table('lite_missions', function (Blueprint $table): void {
            $table->dropColumn('hint_penalty');
        });
    }
};
