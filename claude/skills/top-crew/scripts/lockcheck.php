<?php
// Compares vendor/ with composer.lock in the current directory. Exit 0 only when every package matches.
$read = static fn (string $file) => json_decode((string) @file_get_contents($file), true);
$lock = $read('composer.lock');
$installed = $read('vendor/composer/installed.json');
if (!$lock || !$installed) {
    echo "packages different from composer.lock: unknown (no composer.lock or vendor here)\n";
    exit(2);
}
$have = array_column($installed['packages'] ?? $installed, 'version', 'name');
$want = array_column(array_merge($lock['packages'], $lock['packages-dev']), 'version', 'name');
$different = array_filter($want, static fn ($version, $name) => ($have[$name] ?? null) !== $version, ARRAY_FILTER_USE_BOTH);
foreach ($different as $name => $version) {
    echo $name, ' lock=', $version, ' installed=', $have[$name] ?? 'missing', "\n";
}
echo 'packages different from composer.lock: ', count($different), ' of ', count($want), "\n";
exit($different ? 1 : 0);
