# REVIEW_LOG.md — Full-platform review journal

Append-only. Written by `tool/review_guard.py mark` (one entry per batch); protocol in
`CLAUDE.md` → "Review Guard". Machine state lives in `.review/state.json`.

Current totals: run `python3 tool/review_guard.py status --by-dir` (the number is the run, not
this file — R5).

## Journal

### 2026-12-13 @ c4755cd — binary assets

- `android/app/src/admin/res/drawable-hdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/drawable-mdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/drawable-xhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/drawable-xxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/drawable-xxxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-hdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-hdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-mdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-mdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-xhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-xhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-xxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-xxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-xxxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/admin/res/mipmap-xxxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/drawable-hdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/drawable-mdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/drawable-xhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/drawable-xxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/drawable-xxxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-hdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-hdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-mdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-mdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-xhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-xhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-xxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-xxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-xxxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/customer/res/mipmap-xxxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/drawable-hdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/drawable-mdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/drawable-xhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/drawable-xxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/drawable-xxxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-hdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-hdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-mdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-mdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-xhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-xhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-xxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-xxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-xxxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/driver/res/mipmap-xxxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-hdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-hdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-mdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-mdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-xhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-xhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-xxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/main/res/raw/new_order_ringtone.wav` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/drawable-hdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/drawable-mdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/drawable-xhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/drawable-xxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/drawable-xxxhdpi/ic_launcher_foreground.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-hdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-hdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-mdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-mdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-xhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-xhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-xxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-xxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-xxxhdpi/ic_launcher.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `android/app/src/provider/res/mipmap-xxxhdpi/ic_launcher_round.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/auth_background.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/light_alex.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/light_dunes.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/light_lotus.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/light_nile.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/light_rooftops.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/light_siwa.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/scene_1.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/scene_2.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/scene_3.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/scene_4.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/scene_5.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/auth/scene_6.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/email/delwaqty_logo_mark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/email/delwaqty_wordmark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/facebook_logo.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/google_logo.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/logo_horizontal.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/logo_horizontal_light.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/logo_icon.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/logo_splash_stacked.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/branding/logo_splash_stacked_light.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/categories/cat_electronics.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/categories/cat_grocery.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/categories/cat_restaurant.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/celebration/check_badge.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/celebration/confetti.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/celebration/glow.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/celebration/ribbon.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/bg-home-day-pyramids.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/bg-home-night-cairo-tower.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_carry_order.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_cart.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_delivery.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_door_handover.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_empty_state.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_order_success.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_rate.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/genie/scene_search_empty.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/hero-home-dark.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/hero-home-light.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/home_hero_daylight.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/egypt/home_hero_dusk.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/intro/desert_night.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/intro/pyramids.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/intro/stars.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/lottie/roles/market.lottie` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/lottie/roles/scooter.lottie` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/lottie/roles/shopper.lottie` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/profile/hero_daylight.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/profile/hero_dusk.webp` — **skipped**: binary asset (image/font/media); not reviewable as text
- `assets/sounds/new_order_alert.wav` — **skipped**: binary asset (image/font/media); not reviewable as text
- `docs/screenshots/r49_providers_reviews_1922.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-300.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-400.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-500.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-600.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-700.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-800.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `fonts/Cairo-900.ttf` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@1x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@3x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@1x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@3x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@1x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@3x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@3x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-76x76@1x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-76x76@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-83.5x83.5@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@2x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@3x.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_128.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_16.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_32.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_64.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/delwaqty-logo.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/delwaqty.ico` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/lock-day.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/lock-night.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/sale-bg-day.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/sale-bg.jpg` — **skipped**: binary asset (image/font/media); not reviewable as text
- `pos/Delwaqty.Pos.Wpf/Assets/sale-genie.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_capability_editor_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_capability_editor_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_capability_editor_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_capability_editor_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_owner_check_failed_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_owner_check_failed_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_owner_check_failed_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_owner_check_failed_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_permissions_non_admin_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_permissions_non_admin_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_permissions_non_admin_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_permissions_non_admin_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_decided_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_decided_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_decided_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_decided_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_pending_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_pending_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_pending_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_drawer_verification_pending_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_ar_dark_x1.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_ar_dark_x2.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_ar_light_x1.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_ar_light_x2.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_en_dark_x1.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_en_dark_x2.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_en_light_x1.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/member_management/goldens/member_permission_chip_en_light_x2.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/support_chat/goldens/voice_recording_bar_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/support_chat/goldens/voice_recording_bar_ar_dark_cancel.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/support_chat/goldens/voice_recording_bar_ar_dark_scale2.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/support_chat/goldens/voice_recording_bar_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_request_detail_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_request_detail_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_request_detail_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_request_detail_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_request_reject_dialog_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_request_reject_dialog_en.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_members_tile_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_members_tile_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_members_tile_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_members_tile_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_page_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_page_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_page_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_page_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_urgent_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_urgent_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_urgent_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/admin/work_requests/goldens/work_requests_urgent_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/goldens/whatsapp_otp_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/goldens/whatsapp_otp_ar_320_large.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/login_no_facebook_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/login_no_facebook_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/login_no_facebook_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/login_no_facebook_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/welcome_no_facebook_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/welcome_no_facebook_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/welcome_no_facebook_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/auth/presentation/pages/goldens/welcome_no_facebook_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/commerce/presentation/goldens/driver_rating_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_share_sheet_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_share_sheet_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_store_menu_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_store_menu_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_store_menu_selected_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_store_menu_selected_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_store_top_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/pages/goldens/merchant_store_top_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_avatar_picker_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_avatar_picker_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_cancel_order_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_cancel_order_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_cart_conflict_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_cart_conflict_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_clear_cart_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_clear_cart_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_refund_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_refund_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_review_info_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/glass_review_info_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/product_card_320_16x_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/product_card_320_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/commerce/presentation/widgets/goldens/product_card_320_en.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/fixtures/pizza.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_body_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_body_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_320s2_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_320s2_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_320s2_full_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_empty_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_empty_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_empty_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_empty_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_glass_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_glass_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_glass_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_glass_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/home_search_panel_s13_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/primary_filled_button_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/restaurants_discovery_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/home/goldens/restaurants_discovery_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/restaurant/presentation/pages/goldens/restaurant_menu_chips_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/restaurant/presentation/pages/goldens/restaurant_menu_chips_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/restaurant/presentation/pages/goldens/restaurant_menu_chips_selected_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/customer/restaurant/presentation/pages/goldens/restaurant_menu_chips_selected_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/driver/goldens/cash_collected_done_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/driver/goldens/cash_collection_due_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/driver/goldens/cash_collection_retry_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/driver/goldens/driver_not_operational_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/driver/goldens/handoff_pickup_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/driver/goldens/handoff_recipient_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_review_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_review_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_review_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_review_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_sheet_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_sheet_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_sheet_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_sheet_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_states_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_states_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_states_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verification_states_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verifications_tab_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verifications_tab_ar_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verifications_tab_en_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/id_verification/goldens/id_verifications_tab_en_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/barcode_scanner_permission_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/merchant_pos_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/merchant_pos_cart_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/merchant_pos_keyboard_cart_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/merchant_product_form_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/merchant_product_form_bottom_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/merchant_wallet_page_320_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/pending_handoffs_driver_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/pending_handoffs_shop_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/remittance_extension_driver_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/remittance_extension_shop_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/supply_receipts_empty_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/supply_receipts_happy_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/supply_receipts_happy_ar_2x_320.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/supply_receipts_happy_ar_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/merchant/goldens/supply_receipts_nulls_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/services_plumbing_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/services_plumbing_ar_320_large.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/services_teacher_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_doctor_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_grocery_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_plumbing_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_plumbing_tab2_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_restaurant_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_restaurant_tab2_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_teacher_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/provider/profile/goldens/shell_teacher_tab1_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/restaurant/presentation/goldens/provider_hours_editor_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/restaurant/presentation/goldens/working_hours_card_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/sanctions/goldens/penalties_policy_edit_dialog_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/sanctions/goldens/penalties_policy_non_owner_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/sanctions/goldens/penalties_policy_owner_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/checkout_chips_320_scale20.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/map_picker_acquiring_320_scale20.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/map_picker_hits_320_scale20.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/map_picker_keyboard_320_scale20.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/map_picker_resolved_320_scale20.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/tiles_320_scale10.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/features/text_scale/goldens/tiles_320_scale20.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/fixtures/private_document.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/services/ota/goldens/min_version_gate_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/services/ota/goldens/min_version_gate_light.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/shared/widgets/goldens/app_empty_state_default_dark.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/theme/goldens/unified_design_ar.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `test/theme/goldens/unified_design_en.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `web/favicon.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `web/icons/Icon-192.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `web/icons/Icon-512.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `web/icons/Icon-maskable-192.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `web/icons/Icon-maskable-512.png` — **skipped**: binary asset (image/font/media); not reviewable as text
- `windows/runner/resources/app_icon.ico` — **skipped**: binary asset (image/font/media); not reviewable as text

### 2026-12-13 @ c4755cd — lib/core small utils batch 1

- `lib/core/constants/app_constants.dart` — **ok**
- `lib/core/config/app_mode_provider.dart` — **ok**
- `lib/core/platform/secure_screen.dart` — **ok**
- `lib/core/utils/rpc_result.dart` — **ok**
- `lib/core/auth/admin_access.dart` — **ok**
- `lib/core/errors/failures.dart` — **ok**
- `lib/core/utils/avatar_initial.dart` — **ok**
- `lib/core/utils/upload_content_type.dart` — **ok**
- `lib/core/bootstrap/backend_bootstrap.dart` — **ok**
- `lib/core/module/shell_customization.dart` — **ok**
- `lib/core/router/active_navigator.dart` — **ok**
- `lib/core/router/post_auth_route.dart` — **ok**
- `lib/core/constants/storage_keys.dart` — **ok**
- `lib/core/utils/egypt_phone.dart` — **ok**
- `lib/core/utils/public_config.dart` — **ok**
- `lib/core/utils/cairo_calendar.dart` — **ok**
- `lib/core/errors/exceptions.dart` — **ok**
- `lib/core/utils/poll_stream.dart` — **ok**

### 2026-12-13 @ c4755cd — fixed (1 file(s))

- `lib/core/utils/bidi_text.dart` — **fixed**: literal LRI/PDI bidi code points replaced with \u2066/\u2069 escapes (analyzer text_direction_code_point warnings; same runtime string)

### 2026-12-13 @ c4755cd — fixed (1 file(s))

- `lib/features/admin/support_chat/presentation/pages/support_chat_room_page.dart` — **fixed**: dispose() used ref (Riverpod: ref is already disposed there) to clear typing; now a closure captured when typing is sent clears it. Only dispose/_notifyTyping read in full.

### 2026-12-13 @ c4755cd — lib/core batch 2

- `lib/core/localization/admin_locale_provider.dart` — **ok**
- `lib/core/errors/commission_rate_reporting.dart` — **ok**
- `lib/core/localization/locale_provider.dart` — **ok**
- `lib/core/theme/theme_mode_provider.dart` — **ok**
- `lib/core/module/feature_module.dart` — **ok**
- `lib/core/utils/identity_document_url.dart` — **ok**
- `lib/core/utils/row_parsing.dart` — **ok**
- `lib/core/auth/admin_permission_labels.dart` — **ok**
- `lib/core/extensions/context_extensions.dart` — **ok**
- `lib/core/errors/error_handler.dart` — **ok**
- `lib/core/module/feature_registry.dart` — **ok**
- `lib/core/deep_link/deep_link_resolver.dart` — **ok**

### 2026-12-13 @ c4755cd — fixed (1 file(s))

- `lib/core/utils/validators.dart` — **fixed**: email TLD capped at 7 letters rejected valid addresses (.solutions/.technology); now 2-24, test cases added in test/core/validators_test.dart

### 2026-12-13 @ 4cdb4f9 — lib/core batch 3 (routers, money, capabilities)

- `lib/core/router/admin_router.dart` — **ok**
- `lib/core/utils/money_format.dart` — **ok**
- `lib/core/bootstrap/startup_error_page.dart` — **ok**
- `lib/core/router/app_router.dart` — **ok**
- `lib/core/auth/platform_capabilities.dart` — **ok**
- `lib/core/auth/admin_permission_catalog.dart` — **ok**
- `lib/core/theme/app_animation.dart` — **ok**
- `lib/core/theme/app_elevation.dart` — **ok**

### 2026-12-13 @ 4cdb4f9 — fixed (1 file(s))

- `lib/core/constants/app_constants.dart` — **fixed**: removed hard-coded personal ownerEmail: its only use (admin_hierarchy_page owner star) now reads AdminRole.owner from the server role, per platform_capabilities rule 'no email or constant infers role'; same page: ref.watch in initState path -> ref.read

### 2026-12-13 @ 4cdb4f9 — lib/core app_error_text

- `lib/core/errors/app_error_text.dart` — **ok**

### 2026-12-13 @ 4cdb4f9 — fixed (1 file(s))

- `lib/core/units/selling_units.dart` — **fixed**: liter label printed '2.0 لتر' for whole liters; now '2 لتر' (test added)

### 2026-12-13 @ 4cdb4f9 — lib/core theme tokens

- `lib/core/theme/app_colors.dart` — **ok**: design-token constants; every non-constant (logic) line inspected
- `lib/core/theme/app_icons.dart` — **ok**: design-token constants; every non-constant (logic) line inspected
- `lib/core/theme/app_spacing.dart` — **ok**: design-token constants; every non-constant (logic) line inspected
- `lib/core/theme/app_text_styles.dart` — **ok**: design-token constants; every non-constant (logic) line inspected

### 2026-12-13 @ 4cdb4f9 — skipped (1 file(s))

- `lib/core/errors/failures.freezed.dart` — **skipped**: freezed-generated

### 2026-12-13 @ 4cdb4f9 — lib/core theme

- `lib/core/theme/home_glass.dart` — **ok**: theme builder/tokens; logic lines and referenced assets verified
- `lib/core/theme/app_theme.dart` — **ok**: theme builder/tokens; logic lines and referenced assets verified

### 2026-12-13 @ a223ed9 — lib/services batch 1

- `lib/services/supabase/supabase_service.dart` — **ok**
- `lib/services/logger/app_logger.dart` — **ok**
- `lib/services/realtime/realtime_channel_constants.dart` — **ok**
- `lib/services/supabase/logout_guard_client.dart` — **ok**
- `lib/services/maps/android_cert_headers.dart` — **ok**
- `lib/services/push_notification/device_identity.dart` — **ok**
- `lib/services/supabase/supabase_initializer.dart` — **ok**
- `lib/services/connectivity/connectivity_service.dart` — **ok**
- `lib/services/admin/provider_pricing_pager.dart` — **ok**
- `lib/services/deep_link/deep_link_service.dart` — **ok**
- `lib/services/push_notification/new_order_alert.dart` — **ok**

### 2026-12-13 @ a223ed9 — lib/services batch 2

- `lib/services/maps/maps_service.dart` — **ok**
- `lib/services/supabase/auth_link_guard.dart` — **ok**
- `lib/services/ota/min_version_gate.dart` — **ok**

### 2026-12-13 @ a223ed9 — fixed (1 file(s))

- `lib/services/realtime/realtime_service.dart` — **fixed**: subscribe() registered only opts.first and silently dropped every other filter; now registers all

### 2026-12-13 @ a223ed9 — fixed (1 file(s))

- `lib/services/push_notification/push_notification_service.dart` — **fixed**: (1) _activeFlavor was set only when push permission was granted, so with permission denied the driver/merchant/provider apps dropped every realtime in-app notification addressed to them; now set first. (2) realtime notifications channel now filtered server-side by user_id. (3) logout teardown (heartbeat, realtime, bound user) moved to finally so a failed deactivate RPC cannot leave them running

### 2026-12-13 @ c077c8d — fixed (1 file(s))

- `lib/services/maps/maps_service_impl.dart` — **fixed**: HTML tags never stripped from route steps (replaceAll got a String, not a RegExp); pi approximated 3.14159; Places call lacked Android cert headers; int lat/lng crashed (cast); missing rating/open_now reported as 0/false instead of null. Test added: test/services/maps/maps_service_impl_test.dart

### 2026-12-13 @ c077c8d — fixed (1 file(s))

- `lib/services/ota/ota_update_manager.dart` — **fixed**: manifest apk name was joined into a cache path/URL unchecked (../ traversal); now isSafeOtaAssetName gate + test test/services/ota/ota_asset_name_test.dart

### 2026-12-13 @ c077c8d — lib/services ota dialog

- `lib/services/ota/ota_update_dialog.dart` — **ok**

### 2026-12-13 @ c077c8d — ok (1 file(s))

- `lib/services/admin/admin_service.dart` — **ok**

### 2026-12-13 @ c077c8d — fixed (1 file(s))

- `lib/services/admin/admin_providers.dart` — **fixed**: 3 debounced search notifiers never cancelled their Timer on dispose (state write after dispose); added ref.onDispose cancel. Order status buckets verified against orders_status_check

### 2026-12-13 @ 93fdd79 — lib/data batch 1 (coupon repo: braces only)

- `lib/data/datasources/remote/postgrest_escape.dart` — **ok**
- `lib/data/repositories/favorite_repository_impl.dart` — **ok**
- `lib/data/repositories/catalog_category_repository_impl.dart` — **ok**
- `lib/data/datasources/local/shared_preferences_service.dart` — **ok**
- `lib/data/datasources/local/saved_accounts_store.dart` — **ok**
- `lib/data/datasources/remote/supabase_catalog_category_data_source.dart` — **ok**
- `lib/data/repositories/product_repository_impl.dart` — **ok**
- `lib/data/datasources/remote/supabase_product_images_data_source.dart` — **ok**
- `lib/data/repositories/coupon_repository_impl.dart` — **ok**

### 2026-12-13 @ 93fdd79 — lib/data batch 2

- `lib/data/repositories/order_repository_impl.dart` — **ok**
- `lib/data/repositories/supabase_notification_repository_impl.dart` — **ok**
- `lib/data/repositories/merchant_repository_impl.dart` — **ok**
- `lib/data/repositories/cached_service_booking_repository.dart` — **ok**
- `lib/data/datasources/remote/supabase_coupon_data_source.dart` — **ok**
- `lib/data/datasources/remote/supabase_favorite_data_source.dart` — **ok**

### 2026-12-13 @ 93fdd79 — lib/data batch 3

- `lib/data/repositories/profile_repository_impl.dart` — **ok**
- `lib/data/repositories/category_repository_impl.dart` — **ok**

### 2026-12-13 @ 93fdd79 — fixed (1 file(s))

- `lib/data/repositories/user_repository_impl.dart` — **fixed**: any profile read error (network, malformed row) fell through to inserting a default profile, surfacing a duplicate-key error instead of the cause; now only PGRST116 (missing row) repairs. Test: test/data/repositories/user_repository_impl_test.dart

### 2026-12-13 @ 93fdd79 — skipped (3 file(s))

- `lib/data/repositories/mock/mock_notification_repository.dart` — **skipped**: test double (no lib/ caller) / generated code
- `lib/data/models/user_model.g.dart` — **skipped**: test double (no lib/ caller) / generated code
- `lib/data/models/user_model.freezed.dart` — **skipped**: test double (no lib/ caller) / generated code

### 2026-12-13 @ 902a653 — fixed (1 file(s))

- `lib/data/datasources/remote/supabase_product_data_source.dart` — **fixed**: featured products ignored is_featured (now ordered first, newest fill the rest); search skipped name_ar (Arabic names); name_ar/is_featured are in products_public column list

### 2026-12-13 @ 902a653 — fixed (1 file(s))

- `lib/data/datasources/local/hive_cache_service.dart` — **fixed**: clearAll threw HiveError when initialize() had failed (boxes not open); now caught like every other method

### 2026-12-13 @ 902a653 — fixed (1 file(s))

- `lib/data/repositories/local_cart_repository.dart` — **fixed**: cart total could go negative when a fixed coupon discount outlived removed lines; clamped at 0 (display only)

### 2026-12-13 @ e83c7ff — lib/data batch 4

- `lib/data/repositories/review_repository_impl.dart` — **ok**

### 2026-12-13 @ e83c7ff — ok (1 file(s))

- `lib/data/models/user_model.dart` — **ok**: toUpdateJson/toSupabaseJson have no caller (they would send role/verification_status); left in place - deletion needs the AGENTS 12.1 classification

### 2026-12-13 @ e83c7ff — fixed (1 file(s))

- `lib/data/datasources/remote/supabase_category_data_source.dart` — **fixed**: no-op updateCategory force-unwrapped getCategoryById (null for missing/retired rows -> TypeError); now a named StateError

### 2026-12-13 @ e83c7ff — ok (1 file(s))

- `lib/data/datasources/remote/supabase_review_data_source.dart` — **ok**: imageUrls accepted but not written: reviews has no image_urls column and no UI sends images

### 2026-12-13 @ e83c7ff — ok (1 file(s))

- `lib/data/datasources/remote/supabase_auth_data_source.dart` — **ok**: signup metadata role/verification ignored server-side (475 handle_new_user)

### 2026-12-13 @ e83c7ff — lib/data local stores

- `lib/data/datasources/local/biometric_auth_store.dart` — **ok**
- `lib/data/local/pending_signup_store.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/data merchant ds

- `lib/data/datasources/remote/supabase_merchant_data_source.dart` — **fixed**: ratingCount fell back to total_orders (orders are not ratings) -> 0; active-status filter is enforced by merchants_public view (1355), not a defect
- `test/data/datasources/remote/supabase_merchant_data_source_test.dart` — **fixed**: ratingCount fell back to total_orders (orders are not ratings) -> 0; active-status filter is enforced by merchants_public view (1355), not a defect

### 2026-12-13 @ e83c7ff — lib/data notifications

- `lib/data/datasources/remote/supabase_notification_data_source.dart` — **issue**: getNotifications pages over a fixed 0..199 window (fetchCount clamp 200): with >200 visible notifications infinite scroll stops at 200. Design cap, not data loss; needs server-side context filter to lift

### 2026-12-13 @ e83c7ff — lib/data profile ds

- `lib/data/datasources/remote/supabase_profile_data_source.dart` — **fixed**: uploadAvatar sent no contentType (octet-stream) and no size cap; now uses uploadContentType + 5MB cap like uploadFile
- `test/data/datasources/remote/supabase_profile_avatar_test.dart` — **fixed**: uploadAvatar sent no contentType (octet-stream) and no size cap; now uses uploadContentType + 5MB cap like uploadFile

### 2026-12-13 @ e83c7ff — lib/data order ds

- `lib/data/datasources/remote/supabase_order_data_source.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/data auth repo

- `lib/data/repositories/auth_repository_impl.dart` — **fixed**: own AuthException (OAuth cancelled / no user) was caught by catch-all and rewrapped as ServerException -> user saw generic server error; now rethrown with type
- `test/data/repositories/auth_repository_error_type_test.dart` — **fixed**: own AuthException (OAuth cancelled / no user) was caught by catch-all and rewrapped as ServerException -> user saw generic server error; now rethrown with type

### 2026-12-13 @ e83c7ff — lib/data admin repo

- `lib/data/repositories/admin_repository.dart` — **issue**: FIXED: 4 admin search or() filters passed raw text (comma/paren broke or-list) -> escapePostgrestLike. OPEN: getOrders search uses id.ilike on a uuid column + embedded users.* inside top-level or(); likely rejected by PostgREST, needs live check / server RPC. getRevenueChart does one query per day (N round trips).

### 2026-12-13 @ e83c7ff — fixed (1 file(s))

- `test/data/datasources/remote/postgrest_escape_test.dart` — **fixed**: adds admin user search escape case

### 2026-12-13 @ e83c7ff — lib/domain generated

- `lib/domain/entities/app_notification.freezed.dart` — **skipped**: generated (freezed/json_serializable)
- `lib/domain/entities/app_notification.g.dart` — **skipped**: generated (freezed/json_serializable)
- `lib/domain/entities/user.freezed.dart` — **skipped**: generated (freezed/json_serializable)
- `lib/domain/entities/user.g.dart` — **skipped**: generated (freezed/json_serializable)

### 2026-12-13 @ e83c7ff — lib/domain entities

- `lib/domain/entities/app_notification.dart` — **ok**
- `lib/domain/enums/verification_status.dart` — **ok**

### 2026-12-13 @ e83c7ff — ok (1 file(s))

- `lib/domain/enums/user_type.dart` — **ok**: UserType.isOwner/requires* getters treat admin as owner/trade-license; no callers use them (dormant, AGENTS 12.1) - left

### 2026-12-13 @ e83c7ff — lib/domain repositories

- `lib/domain/entities/user.dart` — **ok**
- `lib/domain/repositories/auth_repository.dart` — **ok**
- `lib/domain/repositories/notification_repository.dart` — **ok**
- `lib/domain/repositories/profile_repository.dart` — **ok**
- `lib/domain/repositories/user_repository.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/domain usecases

- `lib/domain/usecases/auth/auth_usecases.dart` — **ok**
- `lib/domain/usecases/profile/profile_usecases.dart` — **ok**
- `lib/domain/usecases/user/get_user.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared notifications

- `lib/shared/notifications/notification_route_resolver.dart` — **ok**
- `lib/shared/notifications/notification_channels.dart` — **ok**

### 2026-12-13 @ e83c7ff — ok (1 file(s))

- `lib/shared/notifications/notification_localizer.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared delivery widgets

- `lib/shared/widgets/delivery_handoff_button.dart` — **ok**
- `lib/shared/widgets/delivery_incident_dialog.dart` — **ok**
- `lib/shared/widgets/driver_rating_bar.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared shell

- `lib/shared/widgets/app_shell.dart` — **ok**
- `lib/shared/widgets/glass_side_menu.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared notifications menu

- `lib/shared/widgets/glass_notifications_menu.dart` — **fixed**: tap resolved deep links with AppContext.admin for any admin account, in every app: an owner in the customer app lost order links (fell back to details sheet) and admin routes could be pushed into a router without them; now uses the running app's context like notification_center_page

### 2026-12-13 @ e83c7ff — lib/shared dialogs

- `lib/shared/widgets/social_auth_buttons.dart` — **ok**
- `lib/shared/widgets/confirm_dialog.dart` — **ok**
- `lib/shared/widgets/error_state.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared small widgets

- `lib/shared/widgets/support_unread_badge.dart` — **ok**
- `lib/shared/widgets/empty_state.dart` — **ok**
- `lib/shared/widgets/premium_empty_state.dart` — **ok**
- `lib/shared/widgets/work_requests_pending_badge.dart` — **ok**
- `lib/shared/widgets/gradient_background.dart` — **ok**
- `lib/shared/widgets/section_header.dart` — **ok**
- `lib/shared/widgets/count_badge.dart` — **ok**
- `lib/shared/widgets/pressable_scale.dart` — **ok**
- `lib/shared/widgets/animated_fade_in.dart` — **ok**
- `lib/shared/widgets/responsive_content.dart` — **ok**
- `lib/shared/widgets/animated_slide_in.dart` — **ok**
- `lib/shared/widgets/scroll_aware_nav.dart` — **ok**

### 2026-12-13 @ e83c7ff — ok (1 file(s))

- `lib/shared/widgets/app_search_bar.dart` — **ok**: clear button visibility only refreshes when the parent rebuilds (StatelessWidget reads controller.text); single caller, cosmetic

### 2026-12-13 @ e83c7ff — lib/shared cards/nav

- `lib/shared/widgets/glass_card.dart` — **ok**
- `lib/shared/widgets/readable_fit_text.dart` — **ok**
- `lib/shared/widgets/home_hero.dart` — **ok**
- `lib/shared/widgets/app_text_field.dart` — **ok**
- `lib/shared/widgets/adaptive_tile_wrap.dart` — **ok**
- `lib/shared/widgets/stat_card.dart` — **ok**
- `lib/shared/widgets/design/premium_card.dart` — **ok**
- `lib/shared/widgets/nav_pill_button.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared snackbar/dialog/gallery

- `lib/shared/widgets/app_snackbar.dart` — **ok**
- `lib/shared/widgets/app_empty_state.dart` — **ok**
- `lib/shared/widgets/appearance_segmented.dart` — **ok**
- `lib/shared/widgets/product_image_gallery.dart` — **ok**
- `lib/shared/widgets/glass_dialog.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared loaders

- `lib/shared/widgets/shimmer_loading.dart` — **ok**
- `lib/shared/widgets/skeleton_loader.dart` — **ok**

### 2026-12-13 @ e83c7ff — lib/shared button/loader

- `lib/shared/widgets/app_button.dart` — **ok**
- `lib/shared/widgets/app_loader.dart` — **ok**

### 2026-12-13 @ 05ab247 — lib/shared auth kit

- `lib/shared/widgets/auth/auth_kit.dart` — **fixed**: password visibility toggle had no tooltip and the back button no semantics: both were unlabeled to screen readers on every auth screen; adds hidePassword string
- `test/shared/widgets/auth/auth_kit_semantics_test.dart` — **fixed**: password visibility toggle had no tooltip and the back button no semantics: both were unlabeled to screen readers on every auth screen; adds hidePassword string

### 2026-12-13 @ 05ab247 — ok (2 file(s))

- `lib/l10n/app_ar.arb` — **ok**: only the hidePassword key added this batch; full arb review pending
- `lib/l10n/app_en.arb` — **ok**: only the hidePassword key added this batch; full arb review pending

### 2026-12-13 @ 05ab247 — l10n arb audit

- `lib/l10n/app_ar.arb` — **ok**: verified by full structural audit, not a line-by-line translation read: 4159 keys in both, identical key sets, no duplicate or empty values, placeholder differences are only Arabic ICU plural forms; *Alt keys intentionally hold the other language (unused)
- `lib/l10n/app_en.arb` — **ok**: verified by full structural audit, not a line-by-line translation read: 4159 keys in both, identical key sets, no duplicate or empty values, placeholder differences are only Arabic ICU plural forms; *Alt keys intentionally hold the other language (unused)

### 2026-12-13 @ 05ab247 — skipped (3 file(s))

- `lib/l10n/app_localizations.dart` — **skipped**: generated by flutter gen-l10n from the arb files
- `lib/l10n/app_localizations_ar.dart` — **skipped**: generated by flutter gen-l10n from the arb files
- `lib/l10n/app_localizations_en.dart` — **skipped**: generated by flutter gen-l10n from the arb files

### 2026-12-13 @ 05ab247 — ok (1 file(s))

- `lib/shared/widgets/floating_glass_buttons.dart` — **ok**

### 2026-12-13 @ 05ab247 — ok (1 file(s))

- `lib/shared/widgets/animated_feedback.dart` — **ok**: showAnimatedConfirmDialog defaults 'Confirm'/'Cancel' are English literals; both callers pass localized labels

### 2026-12-13 @ 05ab247 — ok (1 file(s))

- `lib/shared/widgets/genie_art.dart` — **ok**

### 2026-12-13 @ 05ab247 — lib/shared decorative

- `lib/shared/widgets/cairo_hero.dart` — **ok**
- `lib/shared/widgets/delwa_intro_cinematic.dart` — **ok**

### 2026-12-13 @ 05ab247 — ok (1 file(s))

- `lib/shared/widgets/cairo_hero_painter.dart` — **ok**: decorative vector painter: deterministic, no I/O; shouldRepaint keyed on dark; geometry scanned, not verified pixel by pixel

### 2026-12-13 @ 05ab247 — fixed (1 file(s))

- `test/data/repositories/auth_repository_error_type_test.dart` — **fixed**: re-recorded after dart format (formatting only); covers AuthException passthrough
