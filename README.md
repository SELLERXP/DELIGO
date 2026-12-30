# DELIGO

Development source: Rider, Driver, Admin and Partner Flutter applications for Algeria.

Baseline: Step 46 source export plus Step 47 fixes and the confirmed AGP 9.3.3 update. The user-reported Step 47 Dart checks (pub/analyze/test) passed on Windows. Android Release builds have not yet been confirmed after AGP 9.3.3.

## Step 48 (independent Partner Android)
- Android application ID: `dz.deligo.deligo_partner`. Uses the same restaurant account, role gate and shared Partner workspace as the web portal. No Firebase client file required.
- Build an ARM64 test-signed APK from `deligo_partner` with `flutter build apk --release --target-platform android-arm64 --split-per-abi --dart-define-from-file=PATH`.
- Alternatively use the manual Actions input `build_partner_android` with only the public config secret. Disable other build inputs if unnecessary.
- Email/password and enabled email-code flows are supported; Google sign-in is hidden for Partner mobile until its OAuth redirect is configured. Foreground order alerts only. Not approved for production; test on Android first.
- Vehicle selection and food checkout feedback now identify specific server failures; the food catalog reloads after returning from checkout. No database permissions or records changed.

## Projects
- `deligo_rider` – customer
- `deligo_driver` – driver
- `deligo_admin` – management
- `deligo_partner` – independent restaurant app (Android and web), sharing admin package components

## Development
Flutter 3.50.3 and JDK 17. Use each app's `flutter pub get`, `flutter analyze --no-fatal-infos`, and `flutter test`. Root GitHub Actions workflow supports manual checks and test builds. Standard Android Gradle wrapper scripts and SDK-compatible gradle.properties were restored because the Windows source export omitted them. iOS project folders were not supplied and are not included.

Provide a local client-only JSON file outside this repository containing SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, and GEOAPIFY_API_KEY. Run the application with `flutter run -d chrome --no-web-resources-cdn --dart-define-from-file=PATH`.

## CI configuration
Configure repository Actions secrets `DELIGO_PUBLIC_CONFIG_JSON` (client-only config), `DELIGO_RIDER_GOOGLE_SERVICES_JSON`, and `DELIGO_DRIVER_GOOGLE_SERVICES_JSON` (Firebase client configurations, not service accounts). The workflows require no elevated Supabase key. Android builds are test-signed, not store releases.

SQL files are preserved from the available source export and Steps 46–47, for reference; they are not a complete database backup or a verified fresh-install migration sequence. Deligo-Dev is currently hosted separately in Supabase.

This repository is public. Never commit service-role/secret keys, passwords, Firebase service accounts, signing keystores, personal data, or live database exports.
