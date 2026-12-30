import 'package:flutter/material.dart';

import 'theme.dart';

class ChatFab extends StatelessWidget {
  final VoidCallback onTap;
  final bool open;
  final bool asking; // 有选区时变成「?」
  const ChatFab({super.key, required this.onTap, this.open = false, this.asking = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: C.ink,
          shape: BoxShape.circle,
          boxShadow: const [BoxShadow(color: Color(0x331A1A2E), blurRadius: 14, offset: Offset(0, 5))],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) => RotationTransition(
            turns: Tween<double>(begin: 0.85, end: 1).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: asking
              ? const Icon(Icons.question_mark, key: ValueKey('ask'), color: Colors.white, size: 26)
              : Icon(
                  open ? Icons.close : Icons.chat_bubble_outline,
                  key: ValueKey<bool>(open),
                  color: Colors.white,
                  size: 24,
                ),
        ),
      ),
    );
  }
}

