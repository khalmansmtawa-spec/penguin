# PENGUIN

Hamisha faili kati ya simu/tablet na kompyuta bila internet.

- Android, tablet na Windows (Flutter, build kupitia GitHub Actions)
- Uunganisho kwa OTP ya tarakimu 6
- Data inasimbwa (X25519 + ChaCha20-Poly1305)
- Hotspot ya PENGUIN (Android) na kuunganisha Wi-Fi (Windows)
- Kuunganisha kwa OTP tu: POKEA (Android 10+) inawasha hotspot `DIRECT-PG-PENGUIN` ambayo password yake inatokana na OTP; TUMA inajiunganisha yenyewe (hakuna QR)
- Kuwasha Wi-Fi/Location/hotspot kwa lazima kulingana na TUMA au POKEA (Android inahitaji kugusa swichi mara moja Android 10+; Windows inawasha yenyewe)
- Kutuma faili nyingi, folda nzima (Windows), historia, kujaribu tena

## Usasishaji wa kiotomatiki
App inaangalia GitHub Releases ikifunguliwa (inahitaji internet na repo iwe public).
Toleo jipya likikuta, kadi ya "SASISHA" inaonekana: Windows inasakinisha kimya kimya (UAC mara moja),
Android inafungua kisakinishi (mtumiaji anabonyeza "Install" mara moja).
Kutoa sasisho: tengeneza Release yenye tag mpya `vX.Y.Z` (kubwa kuliko la zamani). Namba ya toleo
ndani ya app inachukuliwa kutoka kwenye tag, hakuna haja ya kubadilisha pubspec.

## Kutoa toleo
1. Actions -> Build PENGUIN -> Run workflow: unapata APK na installer kama Artifacts.
2. Kwa Release: tengeneza tag, mfano `v1.0.0` (GitHub -> Releases -> Draft new release -> tag `v1.0.0`).
   Action itaweka `PENGUIN-android.apk` na `PENGUIN-Setup.exe` kwenye Release.

Angalia `TEST_CHECKLIST.md` kwa majaribio ya mikono.
