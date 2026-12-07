<?php

use App\Http\Middleware\AuthenticateIdentity;
use Illuminate\Foundation\Http\Middleware\PreventRequestForgery;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Broadcast;
use Illuminate\Support\Facades\Route;

Route::post('/broadcasting/auth', function (Request $request) {
    return Broadcast::connection()->auth($request);
})
    ->middleware(AuthenticateIdentity::class)
    ->withoutMiddleware(PreventRequestForgery::class);

require __DIR__.'/channels.php';

Route::get('/', function () {
    return redirect('/control');
});
