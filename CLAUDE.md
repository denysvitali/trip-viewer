# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

An alternative Flutter client for viewing trip itineraries. Fetches trip data from `wanderlog.com/api/tripPlans/{tripId}` and displays it with a timeline view, map, expenses, and packing lists. Primary target is Android with web support.

## Build & Dev Commands

```bash
# Install dependencies
flutter pub get

# Code generation (required after model changes)
# Never hand-edit generated files (e.g. *.g.dart, *.gen.dart, *.freezed.dart,
# *.config.dart, l10n/*.dart). Change the source and rerun build_runner / gen-l10n.
flutter pub run build_runner build --delete-conflicting-outputs

# Localization generation
flutter gen-l10n

# Run tests
flutter test

# Run a single test file
flutter test test/trip_id_test.dart

# Lint
flutter analyze --no-fatal-infos --no-fatal-warnings

# Debug APK
flutter build apk --debug --target-platform android-arm64

# Release AAB (requires keystore setup)
flutter build appbundle --release

# Web
flutter build web --release --base-href '/'
```

Map functionality uses MapLibre. No access token is required.

## Architecture

**State management**: Pure `StatefulWidget` + `setState()`. No Provider/Riverpod/Bloc.

**Data flow**: Provider import reference → provider fetch client → `trip_parser.dart` (`TripPlanResponse.fromJson()`, in an isolate when large) → raw JSON cached in SharedPreferences via `TripCacheService` with a 7-day TTL → rendered in UI.

**Key directories under `lib/`**:
- `pages/` — Screen-level widgets. `trip.dart` loads a trip and pages through its days; `day_view.dart` renders one day or undated section. `map_view.dart` draws via `MapSceneRenderer`, the only place that should touch map annotations.
- `models/` — `trip_plan.dart` contains the full data model hierarchy. Uses `@JsonSerializable()` with build_runner-generated `.g.dart` files. `trip_schedule.dart` derives the per-day pages (flights/hotels/transit by date) once per plan.
- `services/` — `trip_provider_service.dart` (provider parsing/fetching, currently Wanderlog only), `trip_storage_service.dart` (local imported trip references), `trip_cache_service.dart` (local trip data cache).
- `widgets/blocks/` — Shared pieces in `block_common.dart`, plus per-block-type widgets (`FlightBlock`, `PlaceBlock`, `HotelBlock`, `TransitBlock`, `NoteBlock`, `GenericBlock`).

**Block polymorphism**: `Block.getBlock()` factory deserializes by `type` field into specific subtypes (place, flight, transit, note, hotel).

**Navigation**: `TripListPage` is home and pushes `TripPage`, which pushes the map, budget, expenses, packing and info pages. `/settings` is the only named route.

## Android Signing

Release builds use an encrypted keystore. The scripts in `android/scripts/` handle decryption (`decrypt-key.sh`) and `key.properties` generation (`setup-keystore.sh`). Required secrets: `DECRYPTION_KEY`, `STORE_PASSWORD`, `KEY_PASSWORD`. Package name: `it.denv.tripviewer`.

## CI/CD

GitHub-hosted Actions runners. Workflows in `.github/workflows/`:
- `ci.yml` — split ubuntu-latest jobs for analyze, test, build-debug, build-release (master → Google Play internal track + GitHub Release), build-web, and deploy to GitHub Pages
- `update-goldens.yml` — manual workflow to regenerate golden test images
