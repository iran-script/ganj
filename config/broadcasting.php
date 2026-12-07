<?php

return [
    'default' => env('BROADCAST_CONNECTION', env('NEXO_REALTIME_ENABLED', false) ? 'reverb' : 'null'),
    'connections' => [
        'reverb' => [
            'driver' => 'reverb',
            'key' => env('REVERB_APP_KEY'),
            'secret' => env('REVERB_APP_SECRET'),
            'app_id' => env('REVERB_APP_ID'),
            'options' => [
                'host' => env('REVERB_HOST', 'reverb'),
                'port' => (int) env('REVERB_PORT', 8080),
                'scheme' => env('REVERB_SCHEME', 'http'),
                'useTLS' => env('REVERB_SCHEME', 'http') === 'https',
                'curl_options' => [
                    CURLOPT_TIMEOUT => (int) env('REVERB_HTTP_TIMEOUT', 5),
                ],
            ],
        ],
        'null' => ['driver' => 'null'],
        'log' => ['driver' => 'log'],
    ],
];
