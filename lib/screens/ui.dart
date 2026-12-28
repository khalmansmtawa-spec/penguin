import 'package:flutter/material.dart';

import '../core/brand.dart';

const Color kNavy = Color(0xFF06215C);
const Color kInk = Color(0xFF0E1B4D);
const LinearGradient kHeader = LinearGradient(colors: [kNavy, kBrand]);

/// Icon za kurasa: (icon, rangi ya juu, rangi ya chini).
const kAudio = (Icons.music_note_rounded, Color(0xFFFF6076), Color(0xFFF01F3C));
const kVideo = (Icons.smart_display_rounded, Color(0xFF32A8FF), Color(0xFF9B22F5));
const kApps = (Icons.dashboard_customize_rounded, Color(0xFF5BB5F5), Color(0xFF2F8FE0));
const kReceived = (Icons.download_rounded, Color(0xFF3D9BFF), Color(0xFF0A5FE0));
const kSent = (Icons.send_rounded, Color(0xFF6CCFCA), Color(0xFF38A8A2));
const kContacts = (Icons.person_rounded, Color(0xFF29A3EA), Color(0xFF0078C8));
const kMessages = (Icons.chat_bubble_rounded, Color(0xFF63EC75), Color(0xFF17BD35));
const kConnect = (Icons.power_rounded, Color(0xFF5C8DFF), Color(0xFF2448C8));

class PageIcon extends StatelessWidget {
  const PageIcon(this.style, {super.key, this.size = 56});
  final (IconData, Color, Color) style;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.26),
          gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [style.$2, style.$3]),
        ),
        child: Icon(style.$1, color: Colors.white, size: size * 0.62),
      );
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.style, this.text, {super.key});
  final (IconData, Color, Color) style;
  final String text;

  @override
  Widget build(BuildContext context) => Row(children: [
        PageIcon(style, size: 34),
        const SizedBox(width: 10),
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      ]);
}
