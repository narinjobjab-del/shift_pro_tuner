# Shift Pro

Flutter BLE fuel-map editor foundation. Target Flutter 3.24.5 / Dart 3.5 / flutter_blue_plus 1.35.12 / Java 17 / Android API 34.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

APK: `build/app/outputs/flutter-apk/app-release.apk`.

## Shift Pro capture findings (read-only, not a vendor specification)

The supplied capture contains a BLE peer named `Shift Pro` (`e2:d8:02:34:38:b6`). In that connection the phone sends data to ATT handle `0x0009`; a CCCD write is visible at handle `0x0007`. The capture export does not include the GATT service/characteristic discovery needed to map those handles to UUIDs. Do not assume `FFE0` / `FFE1` for this ECU.

The capture contains outgoing ASCII lines `#TTUN0` through `#TTUN5`. Each observed map row has this shape:

- `#TTUN` + row digit `0..5`
- 12 groups of four hexadecimal characters
- one trailing byte represented by two hexadecimal characters
- CRLF line ending

This is sufficient to parse a 6x12 set of raw cell values. The known `8.7 -> 8.8` edit corresponds to raw cell value `0x0057 -> 0x0058`; a 0.1 display scale is therefore supported by that comparison. The trailing byte changes alongside modified values, but its checksum algorithm is not verified. The parser in `lib/services/shift_pro_protocol.dart` preserves raw values and the trailing byte without claiming checksum validation.

The capture contains no packets received from the `Shift Pro` peer, so it does not establish ECU ACKs, read-back confirmation, or successful flash writes. Any apparent `#YES_TTUN` tokens in earlier development notes/tests are not supported by this capture and must not be treated as observed acknowledgements. The `#TTUNLD` request is observed as an outgoing line only; acceptance by Shift Pro is unproven. A separate `SCNEXT7004` peer returned `Bad Command` to `#TTUNLD`; that response must not be attributed to Shift Pro.

## Safety and integration boundary

- ECU command transmission is not implemented. The BLE layer is read-only: it can scan, connect, and inventory GATT services/characteristics, but it has no command queue or characteristic write path.
- The BLE UUIDs for Shift Pro, command semantics, row-to-duty / column-to-RPM axes, trailer/checksum algorithm, ACK format, write ordering, commit/flash behavior, and rollback behavior remain unknown.
- The first supplied `7.0 -> 7.1` edit cannot yet be mapped to a unique row/column from the capture because the pre-edit frame and axis labels are absent. Captured values `0x0047` occur in more than one row.
- Demo presets and default map values are not validated calibration data. Do not use them as a real engine tune.
- Verify all future protocol work on a bench ECU with a stable power supply and appropriate engine/electrical safeguards before any vehicle test.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

APK: `build/app/outputs/flutter-apk/app-release.apk`.

GitHub Actions workflow: `.github/workflows/build_apk.yml`.


## Phase 2.2 safety and parser corrections

- Removed the diagnostic-panel buttons that previously attempted generic `#TTUN` sends.
- Removed the placeholder ECU write method and BLE GATT write queue entirely; no UI action can transmit tuning commands.
- Corrected line framing to split on actual LF bytes and strip CR from CRLF lines.
- Removed the unsupported positive-ACK parser/test. The supplied Shift Pro capture does not contain ECU-to-phone packets.
- Added line-framing tests for fragmented notifications, LF/CRLF, empty lines, reset, and oversized partial input.

This revision remains a read-only development build. It is not a validated ECU flashing tool.
