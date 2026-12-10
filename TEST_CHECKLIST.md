# Orodha ya kujaribu PENGUIN

Tumia simu moja ya Android na kompyuta moja ya Windows (tablet ikiwezekana).

## A. Build
- [ ] Action ya Android inapita, APK inapakuliwa
- [ ] Action ya Windows inapita, PENGUIN-Setup.exe inapakuliwa
- [ ] Hatua "Run tests" ni ya kijani (ikiwa nyekundu, nitumie kosa)

## B. Uunganisho (Wi-Fi/hotspot moja)
- [ ] PC: POKEA inaonyesha OTP
- [ ] Simu: TUMA + OTP sahihi -> "Imeunganishwa!" pande zote
- [ ] OTP isiyo sahihi inakataliwa, mara 5 inabadilisha OTP
- [ ] OTP inaisha baada ya dakika 2
- [ ] Njia ya "Andika IP kwa mkono" inafanya kazi

## C. Faili
- [ ] Simu -> PC: picha 1 inafika Desktop\NEW RECEIVED
- [ ] PC -> simu: faili inafika folda ya NEW RECEIVED kwenye hifadhi ya simu
- [ ] Faili kubwa (zaidi ya 500 MB) inafika kamili
- [ ] Faili nyingi kwa pamoja
- [ ] Jina lililopo tayari linakuwa "jina (1).ext"
- [ ] PC: TUMA FOLDA NZIMA -> muundo wa folda unabaki kwenye simu
- [ ] Faili ikishindwa, kitufe cha "Jaribu tena" kinafanya kazi

## D. Hotspot
- [ ] Simu: WASHA HOTSPOT inaonyesha SSID, password na QR
- [ ] PC: UNGANISHA WI-FI inaunganika, kisha POKEA/TUMA inafanya kazi bila internet
- [ ] Tablet: scan QR inaunganika

## E. Historia
- [ ] HISTORIA inaonyesha faili zilizotumwa na kupokelewa

## Hatua ya 1 (v1.1.0): mtandao wa kiotomatiki
- [ ] Simu A: zima Wi-Fi na hotspot, fungua POKEA -> hotspot inawashwa yenyewe na QR/SSID/password vinaonekana.
- [ ] Simu A ikiwa kwenye Wi-Fi tayari -> hotspot haiwashwi, IP inaonekana.
- [ ] Toka kwenye POKEA -> hotspot ya kiotomatiki inazimwa.
- [ ] Zima hotspot kwa mkono wakati POKEA iko wazi -> inawashwa tena ndani ya sekunde ~5 (hadi mara 3).
- [ ] Kataa ruhusa ya Location -> ujumbe wa kosa + kitufe cha JARIBU TENA.
- [ ] TUMA bila Wi-Fi -> ujumbe wa "hujaunganishwa kwenye Wi-Fi" mara moja (si kusubiri).
- [ ] TUMA: unganisha hotspot kuchelewa sekunde chache -> inajaribu tena yenyewe (1/3, 2/3, 3/3).

## Usasishaji wa kiotomatiki (v1.2.0)
- [ ] Sakinisha v1.2.0 (Android: ondoa toleo la zamani kwanza, ufunguo wa kusaini umebadilika; baada ya hapo masasisho yote yanaingia juu ya yaliyopo).
- [ ] Tengeneza Release v1.2.1 (tag) -> subiri Actions imalize.
- [ ] Fungua v1.2.0 ikiwa na internet -> kadi "Toleo jipya 1.2.1" inaonekana.
- [ ] Bonyeza SASISHA (Android): inapakua, inaomba ruhusa ya "Install unknown apps" mara ya kwanza, kisha inasakinisha.
- [ ] Bonyeza SASISHA (Windows): UAC inaonekana, app inajifunga na kufunguka upya na toleo jipya.
- [ ] Bila internet: hakuna kosa, app inafanya kazi kama kawaida.
- [ ] "Angalia sasisho" mwenyewe: ujumbe sahihi (hakuna jipya / imeshindwa).

## Hatua ya 3: kuunganisha kwa OTP tu (bila QR)
- [ ] Simu A (Android 10+): POKEA -> hotspot ya `DIRECT-PG-PENGUIN` inawashwa yenyewe (Wi-Fi iwe imewashwa, Location imeruhusiwa).
- [ ] Simu B (Android 10+): TUMA + OTP -> kisanduku cha mfumo cha kuruhusu kinaonekana, bonyeza Connect -> "Imeunganishwa!" bila kuscan QR.
- [ ] Windows: TUMA + OTP -> inajiunganisha yenyewe kwenye hotspot ya POKEA kisha inaunganisha.
- [ ] OTP inapobadilika (dakika 2 au "OTP mpya"), hotspot inaundwa upya na OTP mpya; OTP ya zamani haiunganishi tena.
- [ ] OTP isiyo sahihi: ujumbe wa OTP si sahihi (si "imeshindwa kujiunganisha").
- [ ] POKEA ikiwa kwenye Wi-Fi ya router: hotspot ya OTP bado inawashwa; kifaa cha TUMA kisicho kwenye Wi-Fi hiyo kinaunganika kwa OTP.
- [ ] POKEA kwenye Android 8/9: njia ya zamani (QR/SSID/password) inaendelea kufanya kazi.
- [ ] Toka kwenye POKEA -> hotspot ya OTP inazimwa. Toka kwenye TUMA -> Android inaachia mtandao.

## Hatua ya 4: kuwasha Wi-Fi / hotspot kwa lazima
- [ ] Android: zima Wi-Fi, bonyeza POKEA -> kisanduku cha Wi-Fi cha mfumo kinatokea, gusa swichi -> app inaendelea yenyewe na hotspot inawashwa.
- [ ] Android: zima Wi-Fi, bonyeza TUMA + OTP -> kisanduku cha Wi-Fi kinatokea, kisha inajiunganisha yenyewe.
- [ ] Android: zima Location, POKEA/TUMA -> ukurasa wa Location unafunguka, washa, rudi kwenye app -> inaendelea.
- [ ] Android: ukiwa kwenye POKEA zima Wi-Fi -> ndani ya sekunde ~5 kisanduku kinatokea tena (inalazimisha).
- [ ] Windows: zima Wi-Fi (Airplane mode au swichi ya programu), TUMA + OTP -> Wi-Fi inawaka yenyewe kisha inajiunganisha.
- [ ] Windows POKEA + simu TUMA: simu inawasha hotspot yake, kompyuta inajiunganisha yenyewe, kisha inaunganisha kwa OTP.
- [ ] Windows ikiwa na swichi ya vifaa (kibodi) iliyozima Wi-Fi: ujumbe wa kosa unaeleweka (programu haiwezi kuwasha).

## Hatua ya 5: simu ya zamani (Android 5-9) kama TUMA
- [ ] Simu ya Android 8/9 ya TUMA + OTP kutoka simu ya Android 10+ ya POKEA -> inajiunganisha yenyewe bila kisanduku chochote na kuunganisha.
- [ ] Ikiisha kuunganika, kutuma faili kunafanya kazi (data ya simu isitumike kimakosa).
- [ ] Kutoka kwenye TUMA -> simu inarudi kwenye Wi-Fi yake ya awali.
- [ ] POKEA ya Android 8/9 na TUMA ya Android 8/9: bado inahitaji njia ya mkono (QR/SSID/password) kwa sababu Android ya zamani haiwezi kutengeneza hotspot yenye password tunayochagua.

## Hatua ya 6: usumbufu mdogo
- [ ] Android 13+: POKEA na TUMA hazifungui ukurasa wa Location (haihitajiki tena).
- [ ] Android 12 na chini: Location ikiwa imezimwa, ukurasa unafunguka mara moja tu, kisha app inaendelea.
- [ ] Android 5-9 (TUMA) na Windows (TUMA): hakuna kisanduku chochote, OTP tu.
- [ ] Android 10+ (TUMA): kisanduku kimoja cha mfumo cha \"Connect\" (Android haiwezi kuondolewa).

## FAILI ZANGU (kufungua faili zote)
- [ ] Android: FAILI ZANGU > Hifadhi ya kifaa > RUHUSU > washa "All files access" > rudi, folda zinaonekana (Download, DCIM, SD card).
- [ ] Pokea faili (picha, txt, pdf, mp4, docx) kisha FAILI ZANGU > Zilizopokelewa: kila moja inafunguka.
- [ ] Picha: zoom kwa vidole, kuteleza kushoto/kulia kati ya picha za folda.
- [ ] txt/json/csv/log: yanaonekana na yanaweza kuchaguliwa/kunakiliwa.
- [ ] PDF/video/audio/docx/apk/zip: zinafunguka kwa app ya mfumo.
- [ ] Windows: drives (C:, D:...) na Downloads/Documents/Desktop zinaonekana; faili linafunguka.
- [ ] Kitufe cha "Chagua faili la kufungua" (juu kulia) kinafungua faili lolote.
- [ ] HISTORIA: gusa faili lililopokelewa, linafunguka.

## FAILI ZANGU v1.4 (orodha moja ya faili zote)
- [ ] Kufungua FAILI ZANGU kunaonyesha faili zote mara moja (hakuna tabs), mpya kwanza, pamoja na zilizofichwa (mf. .nomedia, .thumbnails).
- [ ] Mstari wa maendeleo juu unaonekana wakati wa kutafuta; hesabu ya faili inaongezeka.
- [ ] Picha zinaonyesha picha halisi kama icon; video zinaonyesha frame + alama ya play (Android); PDF/DOCX/ZIP/APK zina icon yenye rangi na alama.
- [ ] Aina ya faili (Picha, Video, Sauti, PDF...) inaonekana chini ya jina kabla ya kufungua.
- [ ] Windows: video zinaonyesha icon ya video (picha ya frame ni ya Android tu).

## Kicheza video na sauti (v1.5.0)
- [ ] Build ya Android na Windows zinapita (media_kit inapakua maktaba za libmpv wakati wa build; ikishindwa, nitumie kosa lote).
- [ ] FAILI ZANGU -> bonyeza video (mp4, mkv, avi, mov): inacheza ndani ya app, picha na sauti zote.
- [ ] Video ya 1080p/4K: inacheza laini bila kukatika (Android: hardware decoding; Windows: GPU).
- [ ] Gusa mara mbili kulia/kushoto (simu): inaruka sekunde 10; kuteleza kwa kidole mlalo: kutafuta; kuteleza wima upande wa kulia: sauti.
- [ ] Windows: Space (cheza/simamisha), mishale (tafuta/sauti), F au F11 (skrini nzima), M (nyamazisha), N/P (inayofuata/iliyopita), [ ] (kasi), Esc.
- [ ] Skrini nzima inaingia na kutoka vizuri (Android inazunguka kwa video pana).
- [ ] MKV yenye nyimbo nyingi za sauti/manukuu: menyu ya Sauti (lugha) na Manukuu zinaonyesha na kubadilisha.
- [ ] Faili la .srt lenye jina sawa na video lipo folda moja: manukuu yanaonekana yenyewe; "Pakia faili la manukuu..." inafanya kazi.
- [ ] Kasi 0.5x hadi 3x: sauti haibadiliki sauti nyembamba/nzito (pitch correction).
- [ ] Funga video katikati, ifungue tena: inaendelea ilipoishia.
- [ ] Video zinazofuata kwenye folda moja zinacheza moja kwa moja (kitufe cha inayofuata/iliyopita).
- [ ] Zaidi -> "Ubora wa juu wa picha (GPU)": washa/zima, picha inabadilika bila kukwama.
- [ ] Faili la sauti (mp3, flac, m4a, ogg, opus, wav): linafunguka kwenye skrini ya "Inacheza sasa", picha ya albamu inaonekana ikiwa imo ndani ya faili.
- [ ] Sauti: Equalizer (presets na slider), ReplayGain, kasi, changanya, rudia, kipima muda cha kulala vinafanya kazi.
- [ ] Nyimbo za folda moja zinacheza mfululizo bila ukimya katikati (gapless).
- [ ] Sauti ikiendelea skrini ikizimwa (Android): angalia na nitumie matokeo (haina notification ya kudhibiti bado).
- [ ] Faili isiyochezeka: ujumbe wa kosa + kitufe cha FUNGUA kwa app nyingine.
- [ ] Ukubwa wa APK mpya (utaongezeka kwa sababu ya maktaba za video) - sawa kwa matumizi?

## Kuunganisha vifaa (ngazi ya njia mbadala za kiotomatiki)
- [ ] Simu <-> simu (Android 10+ POKEA, Android 10+ TUMA): OTP tu, inaunganika bila kuandika kingine.
- [ ] Android 10+ TUMA -> Android 8 au 9 POKEA: POKEA inatafuta hotspot ya TUMA yenyewe (hadi ~65s); TUMA ikishindwa kujiunga inawasha hotspot yake na POKEA inajiunga.
- [ ] Android 5-7 (zamani) kama POKEA au TUMA: hotspot ya OTP inawashwa (ruhusu "Modify system settings" mara moja).
- [ ] Windows TUMA -> simu POKEA: Windows inasubiri na kujaribu mara kadhaa (hadi ~18s) badala ya kushindwa mara moja.
- [ ] Windows POKEA <- simu TUMA: kompyuta inajiunga na hotspot ya simu yenyewe.
- [ ] Kila njia ikishindwa: ujumbe wa msaada unaonekana na unahesabu sekunde; ukiunganisha Wi-Fi kwa mkono PENGUIN inaendelea yenyewe.
- [ ] Vifaa vyote kwenye router/hotspot moja: vinaunganika mara moja bila hotspot ya ziada.
- [ ] Ikishindikana kabisa: "Andika IP kwa mkono" bado inafanya kazi.
