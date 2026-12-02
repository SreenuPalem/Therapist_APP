# BloomRehab App - v2 (app-side motion storage)

## What changed vs. your old main.dart

**Before:** recording lived in ESP32 PSRAM, and "save" wrote it to the ESP's
LittleFS flash. "Play Motion" read it back off flash.

**Now:** the ESP32 never persists anything. It only ever holds ONE live
recording buffer and ONE upload-for-playback buffer, both in PSRAM, both
transient.

1. **Record** — tap Record in the app -> `RECORD` -> ESP/Mega record as
   before -> tap Stop -> `STOP` -> ESP replies `RECORD_STOPPED,<n>`.
2. **Fetch** — app immediately sends `GETDATA`; ESP streams the samples back
   over BLE notifications in batches (`D,w1,w2,w3,p1,p2,p3;...`), ending with
   `DATA_END,<n>`. App sends `CLEARRECORD` once it has everything, freeing the
   ESP's live buffer.
3. **Save** — app asks for a name and writes the motion as a JSON file under
   the app's documents directory (`MotionStorage`). This is now the permanent
   home for saved motions — deleting/reinstalling the app is the only way to
   lose them, same as the old "flash" model but on the phone/tablet instead.
4. **Play** — pick a saved motion, choose mode/threshold/sets/reps/rest.
   "Confirm & Play" uploads the samples to the ESP (`UPLOAD_BEGIN,<n>` ->
   batched `U,...` chunks -> `UPLOAD_END`), then sends
   `PLAYUPLOADED:<mode>[,<thr>],<sets>,<reps>,<rest>`.
5. **Completion** — when all sets/reps finish, the ESP notifies
   `ALL_COMPLETE` and immediately frees its playback buffer in-memory. The
   saved motion file on the phone is untouched, so you can play it again
   any time — only the ESP's working copy is cleared.

## Files

```
firmware/esp32_hx711_mega_ble.ino   -> flash/LittleFS-free ESP32 firmware
                                        (Mega firmware needs NO changes - see
                                        the note at the top of the .ino)
lib/main.dart
lib/models/motion.dart              -> MotionSample, SavedMotion, PlaybackMode
lib/services/ble_link.dart          -> BLE connection + full command protocol
lib/services/motion_storage.dart    -> local JSON persistence for motions
lib/screens/login_screen.dart
lib/screens/register_screen.dart
lib/screens/bluetooth_screen.dart
lib/screens/dashboard_screen.dart
lib/screens/record_screen.dart
lib/screens/motion_recorded_screen.dart
lib/screens/play_motion_list_screen.dart
lib/screens/play_motion_configure_screen.dart
lib/screens/playing_motion_screen.dart
lib/screens/clear_data_screen.dart
lib/widgets/menu_card.dart
lib/widgets/device_status_bar.dart
pubspec.yaml
android_manifest_snippet.xml
```

## Setup

1. `flutter create .` in an empty folder, then drop `lib/` and `pubspec.yaml`
   in over it (or just copy this whole folder and run `flutter pub get`).
2. Merge `android_manifest_snippet.xml` into
   `android/app/src/main/AndroidManifest.xml`, above `<application>`.
3. Flash `firmware/esp32_hx711_mega_ble.ino` to the ESP32-S3. **The Mega
   sketch you already have does not need to change** — the ESP<->Mega UART
   protocol (RECORD/DATA/STOP/PLAY/TARGET/POS/READY/etc.) is identical.
4. `flutter run`.

## Notes / things worth tuning on real hardware

- **Login/Register screens** are UI-only right now (no backend) — they just
  validate non-empty fields and move on. Wire up real auth when you have an
  endpoint for it.
- **Upload/download batch size** is 8 samples per BLE packet. The app
  requests MTU 517 on connect; if a phone's BLE stack doesn't support MTU
  negotiation it still works, just slower. Bump `batchSize` down in
  `ble_link.dart` / `BATCH` in the `.ino` if you see dropped writes on a
  particular phone.
- **Waveform on the Record screen** is a placeholder animation, not live
  load-cell data — wire it to the HX711 values if you want a real-time trace
  (would need the ESP to also stream `weight1/2/3` during recording, which
  it doesn't do today to keep the record loop tight at 10ms).
