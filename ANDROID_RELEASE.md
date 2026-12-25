# Sovereign Front — Android Release & Play Store Signing Guide

## 1. Prerequisites
- **Godot 4.8-stable** with **Android Export Templates** installed (`~/.local/share/godot/export_templates/4.8.stable/`).
- **OpenJDK 17** (`JAVA_HOME` configured).
- **Android SDK** (`cmdline-tools`, `platform-tools`, `build-tools;34.0.0`, `platforms;android-34`, `ndk`).
- Configure **Editor → Editor Settings → Export → Android** with your Java SDK Path and Android SDK Path.
- Install the Gradle Android Build Template via **Project → Install Android Build Template...** (creates `res://android/build/`).

## 2. Generate Release Keystore (Play Store)
Run once and store the keystore + passwords securely offline (NEVER commit `.keystore`/`.jks` files to Git):

```bash
keytool -genkeypair -v \
  -keystore sovereign_front_release.keystore \
  -alias sovereign_front \
  -keyalg RSA -keysize 2048 -validity 10000
```

Configure in Godot **Project → Export → Android → Keystore**:
- `Release`: path to `sovereign_front_release.keystore`
- `Release User`: `sovereign_front`
- `Release Password`: your secure password (or supply via `GODOT_ANDROID_KEYSTORE_RELEASE_*` environment variables in CI).

## 3. Export Preset Verification (`export_presets.cfg` `[preset.1]`)
- `platform="Android"`
- `architectures/arm64-v8a=true` (required for Google Play 64-bit compliance)
- `gradle_build/use_gradle_build=true`
- `gradle_build/export_format=1` (produces signed `.aab` App Bundle for Play Store)
- `include_filter="*.json,*.png,*.gdshader,*.tres"` (packs all raw scenario/data JSON definitions)
- Renderer: `gl_compatibility` (OpenGL ES 3.0) with `textures/vram_compression/import_etc2_astc=true`
- Base Viewport: `1280x720` landscape (`canvas_items`, `expand`), orientation `sensor_landscape` (`4`).

## 4. Build Signed AAB
```bash
mkdir -p android_build && touch android_build/.gdignore
godot --headless --path . --export-release "Android" android_build/sovereign_front.aab
```

## 5. On-Device QA Checklist
- [ ] **Safe-Area Margins:** Verify top HUD & right map-mode bar clear camera cutouts/notches on modern Android phones (`safe_area_margin.gd`).
- [ ] **Touch Targets:** Verify all buttons are easily tappable (`>= 48x48px`) and two-finger pinch-to-zoom anchors accurately to midpoint.
- [ ] **Hardware/Gesture Back (`NOTIFICATION_WM_GO_BACK_REQUEST`):** Closes open modals -> cancels order targeting -> deselects province -> opens Pause Menu.
- [ ] **Pause & Autosave:** Backgrounding the app (`NOTIFICATION_APPLICATION_PAUSED`) creates a verified rolling autosave (`auto_1..auto_3`) in `user://saves/`.
- [ ] **Audio Buses:** Confirm Master/Ambient Drone/SFX sliders persist across restarts and Battery Saver 30 FPS cap reduces heat.
- [ ] **Offline Scenarios/Mods:** Confirm creating and exporting a scenario in **Scenario Editor** immediately lists it inside **New Campaign**.
- [ ] **Play Console Upload:** Upload `android_build/sovereign_front.aab` to Internal Testing track first, verify Play App Signing, and review pre-launch device reports.
