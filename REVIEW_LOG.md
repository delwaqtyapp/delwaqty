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

### 2026-12-13 @ b2208b2 — DB hardening + customer-order payment switch (PR #1926)

- `supabase/migrations/1376_invoker_plpgsql_search_path.sql` — **fixed**: 1376 pins search_path on invoker plpgsql functions; 1377 cash-only switch for customer orders, scope test added
- `supabase/rollback/1376_invoker_plpgsql_search_path_rollback.sql` — **fixed**: 1376 pins search_path on invoker plpgsql functions; 1377 cash-only switch for customer orders, scope test added
- `supabase/tests/1376_invoker_plpgsql_search_path_test.sql` — **fixed**: 1376 pins search_path on invoker plpgsql functions; 1377 cash-only switch for customer orders, scope test added
- `supabase/migrations/1377_order_payment_methods_switch.sql` — **fixed**: 1376 pins search_path on invoker plpgsql functions; 1377 cash-only switch for customer orders, scope test added
- `supabase/rollback/1377_order_payment_methods_switch_rollback.sql` — **fixed**: 1376 pins search_path on invoker plpgsql functions; 1377 cash-only switch for customer orders, scope test added
- `supabase/tests/1377_order_payment_methods_switch_test.sql` — **fixed**: 1376 pins search_path on invoker plpgsql functions; 1377 cash-only switch for customer orders, scope test added

### 2026-12-13 @ 4cb95c0 — PR #1926 review fixes

- `supabase/migrations/1377_order_payment_methods_switch.sql` — **fixed**: code+security review GO; added trigger behaviour tests, empty-list CHECK, 25-resolve assertion
- `supabase/tests/1377_order_payment_methods_switch_test.sql` — **fixed**: code+security review GO; added trigger behaviour tests, empty-list CHECK, 25-resolve assertion
- `supabase/tests/1376_invoker_plpgsql_search_path_test.sql` — **fixed**: code+security review GO; added trigger behaviour tests, empty-list CHECK, 25-resolve assertion

### 2026-12-13 @ 1422f04 — captain-qr

- `lib/core/errors/app_error_text.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/features/customer/delivery/data/datasources/remote/supabase_delivery_data_source.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/features/driver/presentation/pages/captain_pickup_qr_page.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/features/driver/presentation/pages/driver_delivery_detail_page.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/l10n/app_ar.arb` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/l10n/app_en.arb` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/l10n/app_localizations.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/l10n/app_localizations_ar.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `lib/l10n/app_localizations_en.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys
- `test/features/driver/captain_pickup_qr_test.dart` — **fixed**: 1375 cashier QR pickup: OTP refusal USE_CASHIER_QR_SCAN mapped and routed to the pickup QR; QR auto-created, ride polled every 3s, countdown and expiry; new l10n keys

### 2026-12-13 @ f586446 — captain-qr

- `test/features/driver/captain_pickup_qr_test.dart` — **fixed**: review: test format (tall style), no pop when the QR route is not current
- `lib/features/driver/presentation/pages/captain_pickup_qr_page.dart` — **fixed**: review: test format (tall style), no pop when the QR route is not current

### 2026-12-13 @ 79610fe — captain-qr

- `lib/features/driver/presentation/pages/driver_delivery_detail_page.dart` — **fixed**: dart format: single-line forms for the OTP start and snackbars

### 2026-12-13 @ 1422f04 — followup-1926

- `supabase/migrations/1378_order_payment_methods_owner_only.sql` — **fixed**: 1378: order_payment_methods added to the owner-only fields of guard_platform_settings_owner_fields (1317 body otherwise verbatim); rollback restores the 1317 body; pgTAP: non-owner country admin refused, owner allowed
- `supabase/rollback/1378_order_payment_methods_owner_only_rollback.sql` — **fixed**: 1378: order_payment_methods added to the owner-only fields of guard_platform_settings_owner_fields (1317 body otherwise verbatim); rollback restores the 1317 body; pgTAP: non-owner country admin refused, owner allowed
- `supabase/tests/1378_order_payment_methods_owner_only_test.sql` — **fixed**: 1378: order_payment_methods added to the owner-only fields of guard_platform_settings_owner_fields (1317 body otherwise verbatim); rollback restores the 1317 body; pgTAP: non-owner country admin refused, owner allowed

### 2026-12-13 @ 1422f04 — followup-1926

- `tool/review_guard.py` — **fixed**: mark holds an exclusive lock across load, state write and REVIEW_LOG append; files hashed from working-tree content (assume-unchanged/skip-worktree no longer hide edits); show and mark normalise paths to repo-relative POSIX and refuse paths outside the repo; tests against a scratch repo
- `tool/test_review_guard.py` — **fixed**: mark holds an exclusive lock across load, state write and REVIEW_LOG append; files hashed from working-tree content (assume-unchanged/skip-worktree no longer hide edits); show and mark normalise paths to repo-relative POSIX and refuse paths outside the repo; tests against a scratch repo

### 2026-12-13 @ 1422f04 — followup-1926

- `docs/triage/2026-12-13-open-prs.md` — **fixed**: rebased or updated PRs need fresh verdicts at the new head; removed the nonexistent --carry-from option

### 2026-12-13 @ 2e086fb — qr-followup

- `lib/features/driver/presentation/pages/captain_pickup_qr_page.dart` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text
- `test/features/driver/captain_pickup_qr_test.dart` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text
- `lib/l10n/app_en.arb` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text
- `lib/l10n/app_ar.arb` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text
- `lib/l10n/app_localizations.dart` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text
- `lib/l10n/app_localizations_en.dart` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text
- `lib/l10n/app_localizations_ar.dart` — **ok**: CodeRabbit #1927: bounded final reads after expiry, NO_ACTIVE_RIDE check, status-only started text

### 2026-12-13 @ 570c5b6 — pickup-qr-final-reads

- `lib/features/driver/presentation/pages/captain_pickup_qr_page.dart` — **fixed**: last checks after expiry count only reads that start; test for a read held open past expiry
- `test/features/driver/captain_pickup_qr_test.dart` — **fixed**: last checks after expiry count only reads that start; test for a read held open past expiry

### 2026-12-13 @ 246f5da — rg-paths

- `tool/review_guard.py` — **ok**: CodeRabbit #1928: .. through symlinked dir, quote-prefixed names; 12 tests pass, 2 new fail on old code
- `tool/test_review_guard.py` — **ok**: CodeRabbit #1928: .. through symlinked dir, quote-prefixed names; 12 tests pass, 2 new fail on old code

### 2026-12-13 @ 3193bbc — rg-paths

- `tool/review_guard.py` — **ok**: security lane: CR-ending names hashed alone; 13 tests pass, new one fails on prior head
- `tool/test_review_guard.py` — **ok**: security lane: CR-ending names hashed alone; 13 tests pass, new one fails on prior head

### 2026-12-13 @ 570c5b6 — merchant-app-pickup-scan

- `supabase/migrations/1379_merchant_app_pickup_scan.sql` — **fixed**: 1379: merchant_start_delivery RPC, shared handover, start_trip guard for all merchant orders
- `supabase/rollback/1379_merchant_app_pickup_scan_rollback.sql` — **fixed**: 1379: merchant_start_delivery RPC, shared handover, start_trip guard for all merchant orders
- `supabase/tests/1379_merchant_app_pickup_scan_test.sql` — **fixed**: 1379: merchant_start_delivery RPC, shared handover, start_trip guard for all merchant orders
- `supabase/migrations/DEPENDENCIES.txt` — **fixed**: 1379: merchant_start_delivery RPC, shared handover, start_trip guard for all merchant orders

### 2026-12-13 @ 570c5b6 — merchant-app-pickup-scan

- `supabase/tests/1375_cashier_order_status_test.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)
- `supabase/tests/706_merchant_captain_chat_test.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)
- `supabase/tests/delivery_earnings_regression.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)
- `supabase/tests/incident_redispatch_regression.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)
- `supabase/tests/settlement_system_regression.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)
- `supabase/tests/driver_lifecycle_regression.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)
- `supabase/tests/395_platform_credit_test.sql` — **fixed**: merchant-order OTP pickups now expect USE_CASHIER_QR_SCAN / go through the QR scan (1379)

### 2026-12-13 @ 570c5b6 — merchant-app-pickup-scan

- `pos/Delwaqty.Pos.Core/Orders/OrderStatusModels.cs` — **fixed**: till text for PRICE_NOT_AGREED from the shared handover
- `pos/Delwaqty.Pos.Core.Tests/OrderStatusTests.cs` — **fixed**: till text for PRICE_NOT_AGREED from the shared handover

### 2026-12-13 @ 570c5b6 — merchant-app-pickup-scan

- `lib/l10n/app_en.arb` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/l10n/app_ar.arb` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/l10n/app_localizations.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/l10n/app_localizations_ar.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/l10n/app_localizations_en.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/features/provider/merchant/presentation/pages/barcode_scanner_page.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/features/provider/merchant/presentation/pages/merchant_orders_page.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `lib/features/provider/merchant/presentation/widgets/merchant_pickup_scan_button.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app
- `test/features/provider/merchant/merchant_pickup_scan_test.dart` — **fixed**: merchant app scan-captain-QR action + captain QR hint names the merchant app

### 2026-12-13 @ 570c5b6 — merchant-app-pickup-scan

- `lib/features/driver/presentation/pages/captain_pickup_qr_page.dart` — **ok**: read for the merchant scan; no change needed
- `test/features/driver/captain_pickup_qr_test.dart` — **ok**: read for the merchant scan; no change needed
- `lib/shared/widgets/delivery_handoff_button.dart` — **ok**: read for the merchant scan; no change needed
- `.github/workflows/ci.yml` — **ok**: read for the merchant scan; no change needed

### 2026-12-13 @ 570c5b6 — merchant-app-pickup-scan

- `supabase/migrations/1375_cashier_order_status_authority.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)
- `supabase/migrations/471_cashier_actor_foundation.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)
- `supabase/migrations/614_driver_operational_gates.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)
- `supabase/migrations/706_merchant_captain_chat.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)
- `supabase/migrations/749_settlement_fix.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)
- `supabase/migrations/359_close_admin_passthroughs.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)
- `supabase/migrations/835_resolve_merchant_shop_lock.sql` — **ok**: read for 1379 (actor, gates, price guard, 749 token, owner check, staff login)

### 2026-12-13 @ 543604a — merchant-app-pickup-scan

- `lib/features/provider/merchant/presentation/pages/merchant_orders_page.dart` — **fixed**: CodeRabbit #1931: key order rows by id; pin the scanned order id at the tap
- `lib/features/provider/merchant/presentation/widgets/merchant_pickup_scan_button.dart` — **fixed**: CodeRabbit #1931: key order rows by id; pin the scanned order id at the tap

### 2026-12-13 @ 2e54779 — merchant-app-pickup-scan

- `supabase/tests/1379_merchant_app_pickup_scan_test.sql` — **fixed**: 1379 fixes, tests first: matched-arrival record, till bypass refusal, staff order reads (red)
- `test/features/provider/merchant/merchant_pickup_scan_test.dart` — **fixed**: 1379 fixes, tests first: matched-arrival record, till bypass refusal, staff order reads (red)

### 2026-12-13 @ edaf915 — merchant-app-pickup-scan

- `supabase/migrations/1379_merchant_app_pickup_scan.sql` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `supabase/rollback/1379_merchant_app_pickup_scan_rollback.sql` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `supabase/migrations/DEPENDENCIES.txt` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `lib/features/provider/merchant/presentation/widgets/merchant_pickup_scan_button.dart` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `lib/l10n/app_en.arb` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `lib/l10n/app_ar.arb` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `lib/l10n/app_localizations.dart` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `lib/l10n/app_localizations_en.dart` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
- `lib/l10n/app_localizations_ar.dart` — **fixed**: 1379 fixes: matched-arrival record, till bypass refusal, staff order reads
