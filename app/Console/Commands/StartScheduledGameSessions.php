<?php

namespace App\Console\Commands;

use App\Models\GameSession;
use App\Models\User;
use App\Services\Games\SessionService;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('app:start-scheduled-game-sessions')]
#[Description('Command description')]
class StartScheduledGameSessions extends Command
{
    /**
     * Execute the console command.
     */
    public function handle(SessionService $sessions): int
    {
        $due = GameSession::query()->where('status', 'READY')->whereNotNull('scheduled_start_at')
            ->where('scheduled_start_at', '<=', now())->with('game', 'organization')->orderBy('scheduled_start_at')->get();
        foreach ($due as $session) {
            if ($session->gameRules()['start_mode'] !== 'SCHEDULED') {
                continue;
            }
            $actor = User::query()->find($session->created_by);
            if (! $actor || $actor->status !== 'ACTIVE') {
                $this->warn("Skipping {$session->public_id}: creator is unavailable.");

                continue;
            }
            try {
                $sessions->execute($actor, 'start', ['reason' => 'Scheduled game start'], $session->public_id, key: 'scheduled-start-'.$session->public_id);
                $this->info("Started {$session->public_id}.");
            } catch (\Throwable $error) {
                report($error);
                $this->warn("Could not start {$session->public_id}: {$error->getMessage()}");
            }
        }

        return self::SUCCESS;
    }
}
