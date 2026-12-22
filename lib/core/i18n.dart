import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Lugha zinazoungwa mkono. Chaguo-msingi ni Kiingereza.
enum AppLang { en, sw }

class I18n {
  static final ValueNotifier<AppLang> lang = ValueNotifier<AppLang>(AppLang.en);

  static Future<File?> _file() async {
    try {
      final d = await getApplicationSupportDirectory();
      return File('${d.path}${Platform.pathSeparator}language.txt');
    } catch (_) {
      return null;
    }
  }

  /// Soma lugha iliyohifadhiwa (kama ipo). Itaitwa kabla ya runApp.
  static Future<void> load() async {
    try {
      final f = await _file();
      if (f != null && await f.exists()) {
        final v = (await f.readAsString()).trim();
        lang.value = v == 'sw' ? AppLang.sw : AppLang.en;
      }
    } catch (_) {}
  }

  /// Badilisha lugha ya app nzima na ihifadhi.
  static Future<void> set(AppLang l) async {
    lang.value = l;
    try {
      final f = await _file();
      if (f != null) await f.writeAsString(l == AppLang.sw ? 'sw' : 'en');
    } catch (_) {}
  }
}

/// Tafsiri maandishi. [sw] ndiyo maandishi ya Kiswahili (pia ndiyo ufunguo);
/// {0}, {1} ni nafasi za [args]. Kiingereza kikikosa tafsiri, Kiswahili kinaonekana.
String tr(String sw, [List<Object?> args = const []]) {
  var s = I18n.lang.value == AppLang.sw ? sw : (_en[sw] ?? sw);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

const Map<String, String> _en = {
  'Ripoti imenakiliwa': 'Report copied',
  'Nakili ripoti ya tatizo': 'Copy problem report',
  'Vifaa hivi viwili haviwezi kuwasha hotspot vyenyewe (Android 8/9 au kompyuta ya zamani). Njia rahisi: washa hotspot ya simu (Settings > Hotspot), unganisha kifaa kingine kwenye hotspot hiyo, kisha bonyeza UNGANISHA tena. PENGUIN itaviona yenyewe.': 'Neither device can start a hotspot by itself (Android 8/9 or an older computer). Easy way: turn on the phone hotspot (Settings > Hotspot), connect the other device to it, then press CONNECT again. PENGUIN will find them by itself.',
  'Simu hii haikuweza kuwasha hotspot. OTP imebadilishwa: andika OTP MPYA kwenye kifaa cha TUMA. Kifaa cha TUMA kitawasha hotspot na PENGUIN hii itajiunga yenyewe.': 'This phone could not start a hotspot. The OTP has changed: enter the NEW OTP on the SEND device. The SEND device will start the hotspot and this PENGUIN will join it by itself.',
  'PENGUIN inasubiri kifaa cha TUMA kiwashe hotspot kwa OTP hii, kisha itajiunga yenyewe. Andika OTP kwenye kifaa cha TUMA.': 'PENGUIN is waiting for the SEND device to start a hotspot for this OTP, then it will join by itself. Enter the OTP on the SEND device.',
  'Usasishaji haujawashwa kwenye toleo hili (jenga kupitia GitHub Actions).': 'Updates are not enabled in this build (build through GitHub Actions).',
  'Una toleo la hivi karibuni.': 'You have the latest version.',
  'Imeshindwa kuangalia sasisho. Hakikisha una internet.': 'Could not check for updates. Make sure you have internet.',
  'Toleo jipya {0} linapatikana': 'New version {0} available',
  'Sasa una {0}': 'You currently have {0}',
  'SASISHA': 'UPDATE',
  'TUMA (Send)': 'SEND',
  'POKEA (Receive)': 'RECEIVE',
  'HISTORIA': 'HISTORY',
  'HOTSPOT / MTANDAO': 'HOTSPOT / NETWORK',
  'Inaangalia sasisho...': 'Checking for updates...',
  'Angalia sasisho': 'Check for updates',
  'Toleo {0} · Angalia sasisho': 'Version {0} · Check for updates',
  'Lugha': 'Language',
  'Imeunganishwa: {0}': 'Connected: {0}',
  'CHAGUA FAILI NA UTUME': 'CHOOSE FILES AND SEND',
  'TUMA FOLDA NZIMA': 'SEND WHOLE FOLDER',
  'Kutuma kutoka kifaa hiki hakupatikani kwenye muunganisho huu.': 'Sending from this device is not available on this connection.',
  'Faili zinazopokelewa zinahifadhiwa: {0}': 'Received files are saved to: {0}',
  'Fungua folda': 'Open folder',
  'Hakuna faili bado.': 'No files yet.',
  'Zilizotumwa': 'Sent',
  'Zilizopokelewa': 'Received',
  'Jaribu tena': 'Try again',
  'Imeshindwa': 'Failed',
  'Inasubiri': 'Waiting',
  'Futa historia': 'Clear history',
  'Bado hakuna historia.': 'No history yet.',
  'Imetumwa': 'Sent',
  'Imepokelewa': 'Received',
  'IMESHINDWA': 'FAILED',
  'Andika jina la mtandao (SSID).': 'Enter the network name (SSID).',
  'Inaunganisha...': 'Connecting...',
  'Amri ya kuunganisha imetumwa. Ukiona IP hapa chini, umeunganishwa. Sasa nenda POKEA au TUMA.': 'Connect command sent. If you see an IP below, you are connected. Now go to RECEIVE or SEND.',
  'Haipatikani kwenye jukwaa hili.': 'Not available on this platform.',
  'Kifaa hiki hakijaunganishwa kwenye mtandao wowote wa ndani.': 'This device is not connected to any local network.',
  'IP za kifaa hiki: {0}': 'IP addresses of this device: {0}',
  'Onyesha upya': 'Refresh',
  'Washa hotspot ya PENGUIN kwenye simu hii. Haihitaji internet. Kisha unganisha kompyuta au tablet kwenye hotspot hii, na uendelee na POKEA / TUMA.': 'Turn on the PENGUIN hotspot on this phone. No internet needed. Then connect the computer or tablet to this hotspot and continue with RECEIVE / SEND.',
  'WASHA HOTSPOT': 'TURN ON HOTSPOT',
  'Hotspot imewashwa': 'Hotspot is on',
  'Jina (SSID)': 'Name (SSID)',
  '(wazi, hakuna password)': '(open, no password)',
  'Simu au tablet nyingine: scan QR hii kwa kamera ili kuunganika. Kompyuta ya Windows: andika SSID na password kwenye PENGUIN (sehemu ya Hotspot / Mtandao).': 'Another phone or tablet: scan this QR code with the camera to connect. Windows computer: enter the SSID and password in PENGUIN (Hotspot / Network section).',
  'ZIMA HOTSPOT': 'TURN OFF HOTSPOT',
  'Unganisha kompyuta kwenye hotspot ya simu. Washa hotspot ya PENGUIN kwenye simu (au hotspot ya kawaida ya simu), kisha andika jina na password hapa.': 'Connect this computer to the phone hotspot. Turn on the PENGUIN hotspot on the phone (or the normal phone hotspot), then enter the name and password here.',
  'Jina la mtandao (SSID)': 'Network name (SSID)',
  'UNGANISHA WI-FI': 'CONNECT WI-FI',
  'Inatayarisha mtandao...': 'Preparing network...',
  'Hakuna mtandao.': 'No network.',
  'JARIBU TENA': 'TRY AGAIN',
  'Hotspot imewashwa kiotomatiki (inatumia OTP)': 'Hotspot turned on automatically (uses OTP)',
  'Jina: {0}': 'Name: {0}',
  '(wazi)': '(open)',
  'Kifaa cha TUMA kiandike OTP tu: kitajiunganisha chenyewe kwenye hotspot hii. QR ni hiari kwa vifaa vyenye kamera nzuri.': 'The SEND device only needs to enter the OTP: it will connect to this hotspot by itself. The QR code is optional for devices with a good camera.',
  'Kifaa cha TUMA kiunganishwe kwenye hotspot hii (scan QR kwa kamera au andika jina na password), kisha kiandike OTP.': 'Connect the SEND device to this hotspot (scan the QR code with the camera or type the name and password), then enter the OTP.',
  'Haujaunganishwa kwenye Wi-Fi/hotspot': 'Not connected to Wi-Fi/hotspot',
  'Umeunganishwa kwenye mtandao. IP ya kifaa hiki: {0}': 'Connected to the network. IP address of this device: {0}',
  'POKEA': 'RECEIVE',
  'Hitilafu': 'Error',
  'Andika OTP hii kwenye kifaa cha TUMA': 'Enter this OTP on the SEND device',
  'Inaisha baada ya sekunde {0}': 'Expires in {0} seconds',
  'OTP mpya': 'New OTP',
  'Kifaa': 'Device',
  'Andika OTP ya tarakimu 6.': 'Enter the 6-digit OTP.',
  'Inatafuta kifaa cha POKEA...': 'Looking for the RECEIVE device...',
  'TUMA': 'SEND',
  'Andika OTP inayoonekana kwenye kifaa cha POKEA': 'Enter the OTP shown on the RECEIVE device',
  'Hakuna haja ya kuscan QR: PENGUIN itajiunganisha yenyewe kwenye hotspot ya POKEA.': 'No need to scan a QR code: PENGUIN will connect to the RECEIVE hotspot by itself.',
  'Andika IP kwa mkono': 'Enter IP manually',
  'Tumia kama kuunganisha kwa OTP hakufanyi kazi': 'Use this if connecting with the OTP does not work',
  'IP ya kifaa cha POKEA (mf. 192.168.43.1)': 'IP of the RECEIVE device (e.g. 192.168.43.1)',
  'UNGANISHA': 'CONNECT',
  'Ruhusu PENGUIN kusakinisha programu (Install unknown apps) kwenye settings zilizofunguliwa, kisha rudi hapa na ubonyeze JARIBU TENA.': 'Allow PENGUIN to install apps (Install unknown apps) in the settings that opened, then come back here and press TRY AGAIN.',
  'Fuata dirisha la kusakinisha la Android.': 'Follow the Android install window.',
  'Usasishaji hauungwi mkono kwenye jukwaa hili.': 'Updating is not supported on this platform.',
  'Imeshindwa kusasisha: {0}': 'Update failed: {0}',
  'Inasakinisha... PENGUIN itafungwa, kubali ruhusa ya Administrator (Yes) inapoombwa, kisha itafunguka yenyewe.': 'Installing... PENGUIN will close. Accept the Administrator permission (Yes) when asked, then it will reopen by itself.',
  'Inaanza kupakua...': 'Starting download...',
  'Inapakua {0}%': 'Downloading {0}%',
  'FUNGA': 'CLOSE',
  'faili halijakamilika': 'file is incomplete',
  'faili limeharibika (sha256 hailingani)': 'file is corrupted (sha256 mismatch)',
  'PENGUIN - Inasasisha': 'PENGUIN - Updating',
  'PENGUIN: Inasasisha programu. Usifunge dirisha hili.': 'PENGUIN: Updating the app. Do not close this window.',
  'Inasubiri PENGUIN ifungwe...': 'Waiting for PENGUIN to close...',
  'Kubali ruhusa ya Administrator (Yes) inapoombwa...': 'Accept the Administrator permission (Yes) when asked...',
  'Installer (kimya) exit code: ': 'Installer (silent) exit code: ',
  'Installer (kimya) imeshindwa kuanza: ': 'Installer (silent) failed to start: ',
  'Inajaribu installer ya kawaida (fuata maelekezo kwenye dirisha lake)...': 'Trying the normal installer (follow the instructions in its window)...',
  'Installer (kawaida) exit code: ': 'Installer (normal) exit code: ',
  'Installer (kawaida) imeshindwa kuanza: ': 'Installer (normal) failed to start: ',
  'Inafungua PENGUIN...': 'Opening PENGUIN...',
  'Usasishaji haukukamilika (code ': 'Update did not complete (code ',
  '). Maelezo: ': '). Details: ',
  'Imehifadhiwa kwenye folda ya app: {0}': 'Saved in the app folder: {0}',
  'Inapatikana Windows pekee.': 'Available on Windows only.',
  'Imeshindwa kuhifadhi profile ya Wi-Fi: {0}': 'Failed to save the Wi-Fi profile: {0}',
  'Imeshindwa kuunganika: {0}': 'Failed to connect: {0}',
  'Inawasha Wi-Fi...': 'Turning on Wi-Fi...',
  'Washa Wi-Fi: gusa swichi ya Wi-Fi kwenye kisanduku kilichotokea.': 'Turn on Wi-Fi: tap the Wi-Fi switch in the box that appeared.',
  'Inawasha Wi-Fi ya kompyuta...': 'Turning on the computer Wi-Fi...',
  'Washa Location (GPS) kwenye ukurasa uliofunguka, kisha rudi kwenye PENGUIN.': 'Turn on Location (GPS) on the page that opened, then return to PENGUIN.',
  'Imeshindwa kuanza: {0}': 'Failed to start: {0}',
  'Inatafuta hotspot ya kifaa cha TUMA...': 'Looking for the hotspot of the SEND device...',
  'Hujaunganishwa kwenye Wi-Fi. PENGUIN inasubiri kifaa cha TUMA (simu) kiwashe hotspot kwa OTP hii, na itajiunganisha yenyewe. Au unganisha kompyuta kwenye Wi-Fi/hotspot kwa mkono.': 'Not connected to Wi-Fi. PENGUIN is waiting for the SEND device (phone) to turn on a hotspot with this OTP, and it will connect by itself. Or connect the computer to Wi-Fi/hotspot manually.',
  'Hujaunganishwa kwenye Wi-Fi. Unganisha kifaa kwenye hotspot ya simu, kisha rudi hapa.': 'Not connected to Wi-Fi. Connect this device to the phone hotspot, then come back here.',
  'Washa "Portable hotspot" kwenye ukurasa uliofunguka, kisha rudi kwenye PENGUIN. Inasubiri...': 'Turn on "Portable hotspot" on the page that opened, then return to PENGUIN. Waiting...',
  'Inajaribu tena ({0}/{1})...': 'Trying again ({0}/{1})...',
  'Inaunganisha na {0}...': 'Connecting to {0}...',
  'Inajiunganisha kwenye hotspot ya POKEA...': 'Connecting to the RECEIVE hotspot...',
  'Inaunganisha na kifaa cha POKEA...': 'Connecting to the RECEIVE device...',
  'Inawasha hotspot ya kifaa hiki ili POKEA ijiunganishe...': 'Turning on this device hotspot so RECEIVE can connect...',
  'Inasubiri kifaa cha POKEA kijiunganishe...': 'Waiting for the RECEIVE device to connect...',
  'Kifaa hiki hakijaunganishwa kwenye Wi-Fi wala hotspot. Washa Wi-Fi na uunganishe kwenye hotspot ya kifaa cha POKEA, kisha jaribu tena.': 'This device is not connected to Wi-Fi or a hotspot. Turn on Wi-Fi and connect to the hotspot of the RECEIVE device, then try again.',
  'Hakuna kifaa cha PENGUIN kilichopatikana. Hakikisha vifaa vyote viko kwenye Wi-Fi/hotspot moja na upande wa POKEA umefunguliwa.': 'No PENGUIN device was found. Make sure all devices are on the same Wi-Fi/hotspot and the RECEIVE side is open.',
  'OTP si sahihi. Jaribu tena.': 'The OTP is incorrect. Try again.',
  'Majaribio mengi. Upande wa POKEA umetengeneza OTP mpya.': 'Too many attempts. The RECEIVE side has generated a new OTP.',
  'OTP imeisha muda. Tumia OTP mpya.': 'The OTP has expired. Use the new OTP.',
  'Kifaa hicho tayari kimeunganishwa au kina shughuli.': 'That device is already connected or busy.',
  'Kifaa kilichojibu hakikuthibitishwa. Usiendelee; angalia OTP na mtandao.': 'The device that answered could not be verified. Do not continue; check the OTP and the network.',
  'Jibu lisilotarajiwa kutoka kwa kifaa. Hakikisha ni PENGUIN ya toleo moja.': 'Unexpected reply from the device. Make sure both run the same PENGUIN version.',
  'Kikao hakijakubaliwa. Unganisha tena kwa OTP.': 'The session was not accepted. Connect again with the OTP.',
  'Mpokeaji ameshindwa kuhifadhi faili.': 'The receiver failed to save the file.',
  'Imeshindwa kujiunganisha kwenye hotspot ya POKEA. Hakikisha kifaa cha POKEA kimefunguliwa, kiko karibu, na OTP ni sahihi. Ukiona kisanduku cha kuruhusu muunganisho, bonyeza Connect.': 'Could not connect to the RECEIVE hotspot. Make sure the RECEIVE device is open, nearby, and the OTP is correct. If you see a box asking to allow the connection, press Connect.',
  'Wi-Fi imezimwa na haikuweza kuwashwa. Washa Wi-Fi (au zima Airplane mode) kisha jaribu tena.': 'Wi-Fi is off and could not be turned on. Turn on Wi-Fi (or turn off Airplane mode) and try again.',
  'Kifaa hiki hakina kadi ya Wi-Fi.': 'This device has no Wi-Fi adapter.',
  'Location (GPS) imezimwa. Washa Location kisha jaribu tena.': 'Location (GPS) is off. Turn on Location and try again.',
  'Ruhusa ya Location / Nearby devices inahitajika. Ruhusu kwenye settings za app kisha jaribu tena.': 'Location / Nearby devices permission is required. Allow it in the app settings and try again.',
  'Kifaa hiki (Android ya zamani) hakiwezi kujiunganisha chenyewe. Unganisha Wi-Fi kwa mkono kwenye hotspot ya POKEA, kisha andika OTP.': 'This device (older Android) cannot connect by itself. Connect Wi-Fi manually to the RECEIVE hotspot, then enter the OTP.',
  'Muda umeisha. Jaribu tena.': 'Timed out. Try again.',
  'Imeshindwa kuunganika. Angalia mtandao au firewall ya kompyuta.': 'Could not connect. Check the network or the computer firewall.',
  'Hitilafu: {0}': 'Error: {0}',
  'haijulikani': 'unknown',
  'Ruhusa inahitajika (Location / Nearby devices), na Location (GPS) iwe imewashwa. Ruhusu kwenye settings za app.': 'Permission is required (Location / Nearby devices), and Location (GPS) must be on. Allow it in the app settings.',
  'PENGUIN imejaribu njia zote za kuwasha hotspot kiotomatiki lakini simu hii imezuia. Washa hotspot ya simu kwa mkono (Settings > Hotspot), PENGUIN itaigundua yenyewe.': 'PENGUIN tried every way to turn on the hotspot automatically but this phone blocked it. Turn on the phone hotspot manually (Settings > Hotspot) and PENGUIN will detect it by itself.',
  'Ruhusu PENGUIN "Modify system settings" kwenye ukurasa uliofunguka, rudi kwenye app, kisha bonyeza JARIBU TENA.': 'Allow PENGUIN "Modify system settings" on the page that opened, go back to the app, then press TRY AGAIN.',
  'Wi-Fi imezimwa na haikuweza kuwashwa. Washa Wi-Fi (au zima Airplane mode) kisha bonyeza JARIBU TENA.': 'Wi-Fi is off and could not be turned on. Turn on Wi-Fi (or turn off Airplane mode), then press TRY AGAIN.',
  'Location (GPS) imezimwa. Washa Location kisha bonyeza JARIBU TENA.': 'Location (GPS) is off. Turn on Location, then press TRY AGAIN.',
  'Imeshindwa kuunganika kwenye hotspot ya POKEA. Hakikisha OTP ni sahihi na POKEA imefunguliwa karibu.': 'Could not connect to the RECEIVE hotspot. Make sure the OTP is correct and RECEIVE is open nearby.',
  'Imeshindwa kuwasha hotspot. Zima hotspot ya kawaida na Wi-Fi tethering kisha jaribu tena. ({0})': 'Could not turn on the hotspot. Turn off the normal hotspot and Wi-Fi tethering, then try again. ({0})',
  'Hitilafu ya hotspot: {0}': 'Hotspot error: {0}',
  'FAILI ZANGU': 'MY FILES',
  'Hifadhi ya kifaa': 'Device storage',
  'Chagua faili la kufungua': 'Choose a file to open',
  'Bado hakuna faili zilizopokelewa.': 'No received files yet.',
  'Faili halipo tena': 'File no longer exists',
  'Faili halipo tena: {0}': 'File no longer exists: {0}',
  'Ruhusu ufikiaji wa faili zote ili kuona hifadhi yote ya kifaa.': 'Allow access to all files to see the whole device storage.',
  'RUHUSU': 'ALLOW',
  'Juu': 'Up',
  'Imeshindwa kufungua folda hii. Hakikisha umeruhusu ufikiaji wa faili zote.': 'Could not open this folder. Make sure you allowed access to all files.',
  'Folda hii haina kitu.': 'This folder is empty.',
  'Fungua kwa app nyingine': 'Open with another app',
  'FUNGUA': 'OPEN',
  'Hakuna app ya kufungua faili hili. ({0})': 'No app available to open this file. ({0})',
  'Imeshindwa kufungua: {0}': 'Could not open: {0}',
  'Picha hii haiwezi kuonyeshwa ndani ya app.': 'This image cannot be shown inside the app.',
  'Imeshindwa kusoma faili.': 'Could not read the file.',
  'Faili ni kubwa: inaonyeshwa MB 2 za kwanza tu. Tumia "Fungua kwa app nyingine" kuona lote.': 'Large file: only the first 2 MB are shown. Use "Open with another app" to see everything.',
  'Hati': 'Document',
  'Jedwali': 'Spreadsheet',
  'Wasilisho': 'Presentation',
  'Programu': 'App',
  'Picha': 'Image',
  'Sauti': 'Audio',
  'Mfinyazo': 'Archive',
  'Maandishi': 'Text',
  'Faili': 'File',
  'Faili {0}': 'Files {0}',
  'Inatafuta... Faili {0}': 'Searching... Files {0}',
  'Hakuna faili zilizopatikana.': 'No files found.',
  'Sauti {0}%': 'Volume {0}%',
  'Kasi {0}x': 'Speed {0}x',
  'Kasi ya kucheza': 'Playback speed',
  'Sauti (lugha)': 'Audio track',
  'Manukuu': 'Subtitles',
  'Zima manukuu': 'Off',
  'Otomatiki': 'Auto',
  'Pakia faili la manukuu...': 'Load subtitle file...',
  'Zaidi': 'More',
  'Ubora wa juu wa picha (GPU)': 'High-quality scaling (GPU)',
  'Picha kali zaidi; inatumia nguvu zaidi ya betri/GPU.': 'Sharper picture; uses more battery/GPU.',
  'Ukubwa: {0} x {1}': 'Size: {0} x {1}',
  'Njia {0}': 'Track {0}',
  'Video haiwezi kuchezwa: {0}': 'Cannot play this video: {0}',
  'Sauti haiwezi kuchezwa: {0}': 'Cannot play this audio: {0}',
  'Hakuna sauti mbadala kwenye video hii.': 'No alternative audio tracks in this video.',
  'Rudi': 'Back',
  'Skrini nzima': 'Fullscreen',
  'Inacheza sasa': 'Now playing',
  'Foleni': 'Queue',
  'Nyimbo {0}': '{0} tracks',
  'Kusawazisha sauti (Equalizer)': 'Equalizer',
  'Rudisha': 'Reset',
  'Kawaida': 'Flat',
  'Bass kali': 'Bass boost',
  'Treble kali': 'Treble boost',
  'Sauti ya mtu': 'Vocal',
  'Volume sawa (ReplayGain)': 'Volume leveling (ReplayGain)',
  'Inasawazisha sauti za nyimbo tofauti ziwe na nguvu sawa.': 'Evens out loudness between different tracks.',
  'Kipima muda cha kulala': 'Sleep timer',
  'Zima kipima muda': 'Turn off timer',
  'Dakika {0}': '{0} minutes',
  'Kulala': 'Sleep',
  'Changanya': 'Shuffle',
  'Rudia: zima': 'Repeat: off',
  'Rudia: zote': 'Repeat: all',
  'Rudia: wimbo mmoja': 'Repeat: one',
  'Njia ya mkono: fungua Wi-Fi ya kifaa hiki, unganisha kwenye mtandao huu, kisha rudi ubonyeze UNGANISHA.': 'Manual way: open this device’s Wi-Fi, join this network, then come back and tap CONNECT.',
  'Nakili password': 'Copy password',
  'Kifaa cha TUMA kiandike OTP tu: kitajiunganisha chenyewe kwenye hotspot hii.': 'Just type the OTP on the sending device: it will join this hotspot by itself.',
  'Kifaa cha TUMA kiunganishwe kwenye hotspot hii (andika jina na password), kisha kiandike OTP.': 'Connect the sending device to this hotspot (type the name and password), then enter the OTP.',
};
