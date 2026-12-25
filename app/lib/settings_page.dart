import 'package:flutter/material.dart';
import 'store.dart';
import 'theme.dart';

class SettingsPage extends StatefulWidget {
  final AppSettings settings;
  const SettingsPage({super.key, required this.settings});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController _dataUrl, _baseUrl, _model, _key;
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    _dataUrl = TextEditingController(text: widget.settings.dataUrl);
    _baseUrl = TextEditingController(text: widget.settings.baseUrl);
    _model = TextEditingController(text: widget.settings.model);
    _key = TextEditingController(text: widget.settings.apiKey);
  }

  @override
  void dispose() {
    _dataUrl.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save({bool regenerate = false}) async {
    final s = widget.settings;
    s.dataUrl = _dataUrl.text.trim().isEmpty ? kDefaultDataUrl : _dataUrl.text.trim();
    s.baseUrl = _baseUrl.text.trim().isEmpty ? kDefaultBaseUrl : _baseUrl.text.trim();
    s.model = _model.text.trim().isEmpty ? kDefaultModel : _model.text.trim();
    s.apiKey = _key.text.trim();
    await Store.save(s);
    if (!mounted) return;
    Navigator.pop(context, regenerate ? 'generate' : 'saved');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text('设置', style: serif(20, w: FontWeight.w700)),
        iconTheme: const IconThemeData(color: C.ink),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: C.borderDark)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          _section('AI 点评（用你自己的 API Key）'),
          _hint('点评完全在你的手机上生成：App 把当天数据快照 + 新闻标题发给你填的模型，数字会逐项校验，结果按日期缓存，一天只调一次。Key 存在系统加密存储里，不上传任何服务器。'),
          _field('Base URL（OpenAI 兼容）', _baseUrl, hint: '例：https://cf.api.fan/v1'),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _preset('PackyCode', 'https://cf.api.fan/v1', _baseUrl),
              _preset('DeepSeek', 'https://api.deepseek.com/v1', _baseUrl),
              _preset('OpenAI', 'https://api.openai.com/v1', _baseUrl),
            ],
          ),
          const SizedBox(height: 14),
          _field('模型名', _model, hint: '例：deepseek-chat'),
          const SizedBox(height: 4),
          _field('API Key', _key, obscure: !_showKey, hint: 'sk-…'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() => _showKey = !_showKey),
              child: Text(_showKey ? '隐藏' : '显示', style: sans(12, color: C.accent)),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: C.accent, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                  onPressed: () => _save(regenerate: true),
                  child: Text('保存并生成今日点评', style: sans(14, w: FontWeight.w600, color: Colors.white)),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: C.inkSec, side: const BorderSide(color: C.border), padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                onPressed: () => _save(),
                child: Text('只保存', style: sans(14, w: FontWeight.w600, color: C.inkSec)),
              ),
            ],
          ),
          const SizedBox(height: 28),
          _section('数据'),
          _field('数据地址（data.json）', _dataUrl, hint: kDefaultDataUrl),
          _hint('每天 06:30 自动更新。默认地址打不开时会自动退回：上次缓存 → 安装包内置的当天快照。'),
        ],
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: serif(16, w: FontWeight.w700)),
      );

  Widget _hint(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(t, style: sans(12.5, color: C.inkSec, h: 1.65)),
      );

  Widget _field(String label, TextEditingController c, {String? hint, bool obscure = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: sans(12.5, w: FontWeight.w600, color: C.inkSec)),
            const SizedBox(height: 6),
            TextField(
              controller: c,
              obscureText: obscure,
              style: sans(14),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: sans(13, color: C.inkLight),
                filled: true,
                fillColor: C.card,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: C.border)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: C.accent)),
              ),
            ),
          ],
        ),
      );

  Widget _preset(String label, String url, TextEditingController c) => GestureDetector(
        onTap: () => setState(() => c.text = url),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
          child: Text(label, style: sans(12, w: FontWeight.w500, color: C.inkSec)),
        ),
      );
}
