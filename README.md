# PENGUIN

Hamisha faili kati ya simu/tablet na kompyuta bila internet.

- Android, tablet na Windows (Flutter, build kupitia GitHub Actions)
- Uunganisho kwa OTP ya tarakimu 6
- Data inasimbwa (X25519 + ChaCha20-Poly1305)
- Hotspot ya PENGUIN (Android) na kuunganisha Wi-Fi (Windows)
- Kutuma faili nyingi, folda nzima (Windows), historia, kujaribu tena

## Kutoa toleo
1. Actions -> Build PENGUIN -> Run workflow: unapata APK na installer kama Artifacts.
2. Kwa Release: tengeneza tag, mfano `v1.0.0` (GitHub -> Releases -> Draft new release -> tag `v1.0.0`).
   Action itaweka `PENGUIN-android.apk` na `PENGUIN-Setup.exe` kwenye Release.

Angalia `TEST_CHECKLIST.md` kwa majaribio ya mikono.
