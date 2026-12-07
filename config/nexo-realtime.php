<?php

return [
    'enabled' => (bool) env('NEXO_REALTIME_ENABLED', false),
    'event_name' => env('NEXO_REALTIME_EVENT_NAME', 'nexo.realtime'),
    'allowed_topics' => [
        'game_session.created.v1',
        'game_session.registration_opened.v1',
        'game_session.registration_closed.v1',
        'game_session.team_registered.v1',
        'game_session.started.v1',
        'game_session.paused.v1',
        'game_session.resumed.v1',
        'game_session.finished.v1',
        'game_session.cancelled.v1',
        'score.team_changed.v1',
        'leaderboard.changed.v1',
        'hint.default_consumed.v1',
        'runtime.',
    ],
];
