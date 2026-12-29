/// Maandishi ya QR ya kuunganisha PENGUIN: "PENGUIN:123456".
const String _prefix = 'PENGUIN:';

String linkQr(String otp) => '$_prefix$otp';

/// Inarudisha OTP kama [text] ni QR ya PENGUIN, vinginevyo null.
String? otpFromQr(String text) =>
    RegExp('^$_prefix(\\d{6})\$').firstMatch(text.trim())?.group(1);
