<?php
// Blank live/production credentials in extension settings so a local clone of prod
// can't act on real accounts (calls, deliveries, charges, mailing lists).
// Sandbox/test keys are kept. Run inside the app container (see import-prod.sh).
$prefix = getenv('TI_DB_PREFIX') ?: 'ti_';
$pdo = new PDO('mysql:host=db;dbname=tastyigniter', 'tastyigniter', 'password');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);

$secret = '/^(live|production|prod)_|auth_token$|secret|password|^api_key$|^access_token$/i';

$rows = $pdo->query("SELECT id, item, data FROM {$prefix}extension_settings")->fetchAll(PDO::FETCH_ASSOC);
$update = $pdo->prepare("UPDATE {$prefix}extension_settings SET data = ? WHERE id = ?");
foreach ($rows as $row) {
    $data = json_decode($row['data'] ?? '', true);
    if (!is_array($data)) continue;
    $blanked = [];
    foreach ($data as $key => $value) {
        if (is_string($value) && $value !== '' && preg_match($secret, $key)) {
            $data[$key] = '';
            $blanked[] = $key;
        }
    }
    if ($blanked) {
        $update->execute([json_encode($data), $row['id']]);
        echo "  {$row['item']}: blanked ".implode(', ', $blanked)."\n";
    }
}
