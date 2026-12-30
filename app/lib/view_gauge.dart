import 'package:flutter/material.dart';

import 'theme.dart';

/// 买卖区间刻度：左 0 = 极度适合买入，50 = 观望，100 = 极度适合卖出
const Color kViewBuy = Color(0xFF00874C); // 绿
const Color kViewMid = Color(0xFFB9B2A6); // 灰
const Color kViewSell = Color(0xFFD02020); // 红

/// 分数（0–100，超出会被夹住）→ 刻度条上的比例位置 0..1
double viewScoreFraction(num score) => (score.clamp(0, 100)) / 100.0;

/// 分数 → 区间名（只给文字，不露分数）
String viewZoneName(num score) {
  final v = score.clamp(0, 100);
  if (v < 20) return '极度适合买入';
  if (v < 40) return '偏买入';
  if (v <= 60) return '观望';
  if (v <= 80) return '偏卖出';
  return '极度适合卖出';
}

Color viewZoneColor(num score) {
  final v = score.clamp(0, 100);
  if (v < 40) return kViewBuy;
  if (v <= 60) return C.inkSec;
  return kViewSell;
}

/// 自选股卡片里的「买卖区间」刻度条 + 指针 + AI 原因
class ViewGauge extends StatelessWidget {
  final double score; // 0..100
  final String why;
  const ViewGauge({super.key, required this.score, required this.why});

  @override
  Widget build(BuildContext context) {
    final frac = viewScoreFraction(score);
    final zone = viewZoneName(score);
    final zc = viewZoneColor(score);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: C.bgSec,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('买卖区间', style: sans(10.5, w: FontWeight.w700, color: C.inkLight, ls: 1.2)),
              const Spacer(),
              Text(zone, style: sans(12, w: FontWeight.w800, color: zc)),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 30,
            child: LayoutBuilder(builder: (ctx, cons) {
              final w = cons.maxWidth;
              final x = (w - 16) * frac; // 指针圆心可走范围（留 8px 边距）
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 2,
                    child: Container(
                      height: 10,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        gradient: const LinearGradient(
                          colors: [kViewBuy, Color(0xFF7FAE8E), kViewMid, Color(0xFFD8A79E), kViewSell],
                          stops: [0.0, 0.32, 0.5, 0.68, 1.0],
                        ),
                      ),
                    ),
                  ),
                  // 中点刻度
                  Positioned(
                    left: w / 2 - 0.5,
                    bottom: 2,
                    child: Container(width: 1, height: 10, color: const Color(0x55FFFFFF)),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.5, end: frac),
                    duration: const Duration(milliseconds: 460),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) {
                      final cx = 8 + (w - 16) * v;
                      return Positioned(
                        left: cx - 8,
                        bottom: 6,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CustomPaint(size: const Size(10, 6), painter: _TriPainter(zc)),
                            Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(color: zc, width: 3),
                                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              );
            }),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('适合买入', style: sans(10.5, w: FontWeight.w600, color: kViewBuy)),
              const Spacer(),
              Text('观望', style: sans(10.5, w: FontWeight.w600, color: C.inkLight)),
              const Spacer(),
              Text('适合卖出', style: sans(10.5, w: FontWeight.w600, color: kViewSell)),
            ],
          ),
          const SizedBox(height: 10),
          Text(why, style: sans(13, h: 1.7)),
        ],
      ),
    );
  }
}

class _TriPainter extends CustomPainter {
  final Color color;
  _TriPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(covariant _TriPainter oldDelegate) => oldDelegate.color != color;
}
