<?php

use Illuminate\Support\Facades\Route;

require __DIR__.'/channels.php';

Route::get('/', function () {
    return redirect('/control');
});
