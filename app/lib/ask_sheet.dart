import 'package:flutter/material.dart';

import 'chat_page.dart';
import 'ledger_store.dart';
import 'realtime.dart';
import 'store.dart';
import 'theme.dart';

/// 选句问答的半屏悬浮窗：从 AI 按钮处升起，可上拖到全屏
class AskSheet extends StatefulWidget {
  final Map<String, dynamic> data;
  final Map<String, dynamic>? ed;
  final AppSettings settings;
  final List<Map<String, dynamic>> watchlist;
  final String scope;
  final String quote;
  final VoidCallback onClosed;
  const AskSheet({
    super.key,
    required this.data,
    required this.ed,
    required this.settings,
    required this.watchlist,
    required this.scope,
    required this.quote,
    required this.onClosed,
  });

  @override
  State<AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<AskSheet> with SingleTickerProviderStateMixin {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, String>> _msgs = [];
  late final AnimationController _anim;
  late final AnimationController _snapCtl;
  late String _quote = widget.quote;
  bool _sending = false;
  bool _closing = false;
  String _streaming = '';
  String? _error;

  // 半屏窗高度（占可用高度的比例）：0.58 初始，可无级拖动到 1.0 全屏
  double _frac = _mid;
  static const double _minFrac = 0.34;
  static const double _mid = 0.58;
  static const double _maxFrac = 1.0;
  double _avail = 600; // 可用高度（build 时更新）
  double _dragUp = 0; // 本次拖动累计向上位移（px，向上为正）
  double _snapFrom = 0.58;
  double _snapTo = 0.58;

  static const _quick = ['这句话什么意思？', '为什么这么说？', '这对我有什么影响？'];

  @override
  void initState() {
    super.initState();
    RealtimeHub.ensureFresh(watchCodes: widget.watchlist.map((e) => (e['code'] ?? '').toString()).toList());
    _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
    _anim.forward();
    _snapCtl = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
    _snapCtl.addListener(() {
      final t = Curves.easeOutCubic.transform(_snapCtl.value);
      setState(() => _frac = _snapFrom + (_snapTo - _snapFrom) * t);
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    _snapCtl.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent + 120, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  void _animateTo(double target) {
    target = target.clamp(_minFrac, _maxFrac);
    if ((target - _frac).abs() < 0.002) return;
    _snapCtl.stop();
    _snapFrom = _frac;
    _snapTo = target;
    _snapCtl.duration = Duration(milliseconds: (180 + 250 * (target - _frac).abs() / 0.42).clamp(160, 420).round());
    _snapCtl.forward(from: 0);
  }

  // ---- 拖动把手：无级调高 + 速度/幅度判断 ----
  void _dragStart(DragStartDetails d) {
    _snapCtl.stop();
    _dragUp = 0;
  }

  void _dragUpdate(DragUpdateDetails d) {
    _dragUp += -d.delta.dy; // 向上为正
    setState(() => _frac = (_frac - d.delta.dy / _avail).clamp(_minFrac, _maxFrac));
  }

  void _dragEnd(DragEndDetails d) {
    final next = nextAskSheetFrac(frac: _frac, velocityUp: -(d.primaryVelocity ?? 0), dragUpPx: _dragUp, avail: _avail);
    if (next == null) {
      _close();
    } else {
      _animateTo(next);
    }
  }

  Widget _dragHandle({required Widget child}) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: _dragStart,
        onVerticalDragUpdate: _dragUpdate,
        onVerticalDragEnd: _dragEnd,
        child: child,
      );

  void _close() {
    if (_closing) return;
    _closing = true;
    FocusScope.of(context).unfocus();
    _anim.reverse().whenCompleteOrCancel(() {
      if (mounted) widget.onClosed();
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _sending) return;
    if (preset == null) _input.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _msgs.add({'role': 'user', 'content': text});
      _sending = true;
      _streaming = '';
      _error = null;
    });
    _scrollToEnd();
    try {
      final history = _msgs.map((e) => {'role': e['role']!, 'content': e['content']!}).toList();
      final rt = await RealtimeHub.ensureFresh(
        watchCodes: widget.watchlist.map((e) => (e['code'] ?? '').toString()).toList(),
        maxAge: const Duration(seconds: 10),
      );
      LedgerData? ledger;
      try {
        ledger = await loadLedger();
      } catch (_) {}
      final full = await streamChat(
        s: widget.settings,
        data: widget.data,
        ed: widget.ed,
        watchlist: widget.watchlist,
        scope: widget.scope,
        quoted: _quote,
        rt: rt,
        ledger: ledger,
        history: history,
        onDelta: (soFar) {
          if (mounted) setState(() => _streaming = soFar);
        },
      );
      if (!mounted) return;
      setState(() {
        _msgs.add({'role': 'assistant', 'content': full});
        _streaming = '';
        _sending = false;
      });
      _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _streaming = '';
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = MediaQuery.of(context).viewInsets.bottom;
    final curve = CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic);
    return LayoutBuilder(builder: (ctx, cons) {
      final avail = (cons.maxHeight - kb).clamp(120.0, double.infinity);
      _avail = avail;
      return Stack(
        children: [
          // 遮罩：点空白关掉
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: FadeTransition(
                opacity: _anim,
                child: const ColoredBox(color: Color(0x2E1A1A2E)),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: kb,
            height: avail * _frac,
            child: FadeTransition(
              opacity: _anim,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0.14, 0.22), end: Offset.zero).animate(curve),
                child: _sheet(),
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _sheet() {
    final full = _frac >= 0.995;
    final topInset = MediaQuery.of(context).padding.top;
    return _dragHandle(child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: full ? BorderRadius.zero : const BorderRadius.vertical(top: Radius.circular(20)),
        border: full
            ? null
            : const Border(top: BorderSide(color: C.border), left: BorderSide(color: C.border), right: BorderSide(color: C.border)),
        boxShadow: full ? null : const [BoxShadow(color: Color(0x291A1A2E), blurRadius: 18, offset: Offset(0, -2))],
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(0, 10 + (full ? topInset - 6 : 0), 0, 8),
            child: Container(width: 38, height: 4, decoration: BoxDecoration(color: C.borderDark, borderRadius: BorderRadius.circular(2))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 4, 2),
            child: Row(
              children: [
                Text('✦ 问 AI', style: serif(17, w: FontWeight.w700, color: C.accent)),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(20)),
                  child: Text(ChatScope.byId(widget.scope).label, style: sans(11, w: FontWeight.w600, color: C.inkSec)),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '关闭',
                  onPressed: _close,
                  icon: const Icon(Icons.close, size: 20, color: C.inkSec),
                ),
              ],
            ),
          ),
          if (_quote.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
              decoration: BoxDecoration(
                color: C.bgSec,
                borderRadius: BorderRadius.circular(10),
                border: const Border(left: BorderSide(color: C.accent, width: 3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text('「$_quote」', maxLines: 3, overflow: TextOverflow.ellipsis, style: sans(12.5, color: C.ink, h: 1.55)),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _quote = ''),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, size: 14, color: C.inkLight),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 1, color: C.border),
          Expanded(child: _messages()),
          _inputRow(),
        ],
      ),
    ));
  }

  Widget _messages() {
    if (_msgs.isEmpty && !_sending) {
      return _dragHandle(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          Text('就选中的这句话提问，我会带上「${ChatScope.byId(widget.scope).label}」整块的点评和数据来回答。', style: sans(12.5, color: C.inkSec, h: 1.6)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quick
                .map((q) => GestureDetector(
                      onTap: () => _send(q),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.border)),
                        child: Text(q, style: sans(12.5, color: C.ink)),
                      ),
                    ))
                .toList(),
          ),
            ],
          ),
        ),
      );
    }
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      children: [
        ..._msgs.map((m) => _bubble(m['role'] == 'user', m['content'] ?? '')),
        if (_sending) _bubble(false, _streaming.isEmpty ? '…' : _streaming),
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
            child: Text('出错了：$_error', style: sans(12, color: C.accent, h: 1.5)),
          ),
      ],
    );
  }

  Widget _bubble(bool user, String text) {
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(13, 9, 13, 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
        decoration: BoxDecoration(
          color: user ? C.ink : C.card,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(user ? 12 : 2),
            topRight: Radius.circular(user ? 2 : 12),
            bottomLeft: const Radius.circular(12),
            bottomRight: const Radius.circular(12),
          ),
          border: user ? null : Border.all(color: C.border),
        ),
        child: Text(text, style: sans(13.5, color: user ? Colors.white : C.ink, h: 1.7)),
      ),
    );
  }

  Widget _inputRow() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: const BoxDecoration(color: C.bg, border: Border(top: BorderSide(color: C.border))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                style: sans(14),
                decoration: InputDecoration(
                  hintText: '就这句话问点什么…',
                  hintStyle: sans(13, color: C.inkLight),
                  filled: true,
                  fillColor: C.card,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: C.border)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: C.ink)),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: _sending ? null : () => _send(),
              style: IconButton.styleFrom(backgroundColor: C.ink, foregroundColor: Colors.white),
              icon: const Icon(Icons.arrow_upward, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}


/// 松手时窗该停在哪：返回目标高度比例；null = 关掉。
/// 原则：慢速松手「停在你放手的那个高度」（无级）；
/// 只有明显的甩动才自动吸附：向上快甩（>700px/s）或大幅上拉（>22% 屏高）→ 全屏；
/// 向下快甩（<-1400px/s），或已经拉到最矮还继续往下拽 → 关掉。
double? nextAskSheetFrac({
  required double frac,
  required double velocityUp, // 向上为正 px/s
  required double dragUpPx, // 本次拖动累计向上位移（向上为正）
  required double avail,
}) {
  const minFrac = 0.34;
  const maxFrac = 1.0;
  if (velocityUp > 700) return maxFrac;
  if (dragUpPx > 0.30 * avail && velocityUp > 0) return maxFrac;
  if (velocityUp < -1400) return null;
  if (frac <= minFrac + 0.005 && dragUpPx < -0.10 * avail) return null;
  return frac.clamp(minFrac, maxFrac);
}
