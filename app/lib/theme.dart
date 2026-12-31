import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// 原站 CSS 变量 1:1 搬过来
class C {
  static const bg = Color(0xFFFFFFFF); // 报纸白
  static const bgSec = Color(0xFFF4F4F3);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1A1A2E);
  static const inkSec = Color(0xFF5E5E6B);
  static const inkLight = Color(0xFF9B9BA6);
  static const accent = Color(0xFF8B1D3D);
  static const accentLight = Color(0xFFA8264E);
  static const gold = Color(0xFFB8860B);
  static const up = Color(0xFFD02020);
  static const down = Color(0xFF00874C);
  static const border = Color(0xFFE4E4E2);
  static const borderDark = Color(0xFFCFCFCB);
  static const tipBg = Color(0xFFFBF3E4);
  static const tipBorder = Color(0xFFE8D9B0);
  static const tipInk = Color(0xFF7A5A00);
  static const macroBg = Color(0xFFFAFAF8);
  static const goldLight = Color(0xFFFFD700);
}

TextStyle serif(double size, {FontWeight w = FontWeight.w700, Color color = C.ink, double? h, double? ls}) =>
    GoogleFonts.notoSerifSc(fontSize: size, fontWeight: w, color: color, height: h, letterSpacing: ls);

TextStyle sans(double size, {FontWeight w = FontWeight.w400, Color color = C.ink, double? h, double? ls}) =>
    GoogleFonts.inter(fontSize: size, fontWeight: w, color: color, height: h, letterSpacing: ls);

TextStyle mono(double size, {FontWeight w = FontWeight.w600, Color color = C.ink, double? h, double? ls}) =>
    GoogleFonts.ibmPlexMono(fontSize: size, fontWeight: w, color: color, height: h, letterSpacing: ls);

Color chgColor(num? v) {
  if (v == null) return C.inkLight;
  if (v > 0) return C.up;
  if (v < 0) return C.down;
  return C.inkLight;
}

String fmtPct(num? v, {int d = 2}) {
  if (v == null) return '—';
  final s = v.toStringAsFixed(d);
  return (v > 0 ? '+' : '') + s + '%';
}

String fmtNum(num? v, {int d = 2, bool thousands = true}) {
  if (v == null) return '—';
  final s = v.toStringAsFixed(d);
  if (!thousands) return s;
  final parts = s.split('.');
  final neg = parts[0].startsWith('-');
  var ip = neg ? parts[0].substring(1) : parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < ip.length; i++) {
    if (i > 0 && (ip.length - i) % 3 == 0) buf.write(',');
    buf.write(ip[i]);
  }
  return (neg ? '-' : '') + buf.toString() + (parts.length > 1 ? '.${parts[1]}' : '');
}
