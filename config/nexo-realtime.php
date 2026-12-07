<?php

return [
    'enabled' => (bool) env('NEXO_REALTIME_ENABLED', false),
    'event_name' => env('NEXO_REALTIME_EVENT_NAME', 'nexo.realtime'),
    'allowed_topics' => [
        'leaderboard.changed.v1',
        'runtime.',
        'game_session.started.v1',
        'game_session.paused.v1',
        'game_session.resumed.v1',
        'game_session.finished.v1',
        'game_session.cancelled.v1',
    ],
];
