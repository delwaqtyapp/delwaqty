$ErrorActionPreference = 'Stop'
$env:PUB_CACHE = 'E:\app\pub-cache'
$env:GRADLE_USER_HOME = 'E:\app\.gradle'
$env:CRASHLYTICS_UPLOAD = 'false'
$flutter = 'E:\app\flutter\bin\flutter.bat'
$flavors = @('customer', 'admin', 'driver', 'provider')

Write-Host "===== GATE 1: flutter analyze (must be 0 errors) ====="
& $flutter analyze --no-fatal-infos --no-fatal-warnings
if ($LASTEXITCODE -ne 0) { throw "flutter analyze FAILED - aborting release." }

Write-Host "===== GATE 2: flutter test (must pass) ====="
& $flutter test --no-pub --concurrency=2
if ($LASTEXITCODE -ne 0) { throw "flutter test FAILED - aborting release." }

# Release builds stay split-per-ABI: these are the artifacts people download,
# so file size matters. CI's pull-request check is a different job - one
# universal APK with both ABIs, built only to prove the code compiles - so do
# not mirror this script from ci.yml.
foreach ($f in $flavors) {
    Write-Host "===== APK release split-per-ABI: $f ====="
    & $flutter build apk --release --split-per-abi --flavor $f --target lib/$f/main.dart --dart-define-from-file=.env.dev
    if ($LASTEXITCODE -ne 0) { throw "APK build FAILED for $f" }

    Write-Host "===== AAB release: $f ====="
    & $flutter build appbundle --release --flavor $f --target lib/$f/main.dart --dart-define-from-file=.env.dev
    if ($LASTEXITCODE -ne 0) { throw "AAB build FAILED for $f" }
}

Write-Host "ALL FOUR DELWAQTY APPS BUILT SUCCESSFULLY (APK + AAB), ZERO ERRORS."
