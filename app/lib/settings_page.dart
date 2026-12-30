import 'package:flutter/material.dart';
import 'editorial.dart';
import 'store.dart';
import 'theme.dart';

class SettingsPage extends StatefulWidget {
  final AppSettings settings;
  final List<String> sources; // 数据来源（来自 data.json 的 sources）
  const SettingsPage({super.key, required this.settings, this.sources = const []});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController _dataUrl, _baseUrl, _model, _key;
  bool _showKey = false;
  late bool _thinking;
  List<String> _models = [];
  bool _modelsBusy = false;
  String? _modelsMsg;
  String? _probeMsg;
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    _dataUrl = TextEditingController(text: widget.settings.dataUrl);
    _baseUrl = TextEditingController(text: widget.settings.baseUrl);
    _model = TextEditingController(text: widget.settings.model);
    _key = TextEditingController(text: widget.settings.apiKey);
    _thinking = widget.settings.thinking;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProbeCache());
  }

  String _probeKey() => '${_baseUrl.text.trim()}|${_model.text.trim()}|${_thinking ? 1 : 0}';

  String _probeText(bool thinkingActual) {
    if (_thinking) {
      return thinkingActual ? '✓ 已开启思考' : '这个模型本来就不思考（开不开都一样）';
    }
    return thinkingActual
        ? '⚠ 该模型默认思考、这个接口关不掉；想不思考请换个模型（gpt / claude 系默认不思考）'
        : '✓ 已关闭思考';
  }

  Future<void> _loadProbeCache() async {
    final cached = await Store.probeCache(_probeKey());
    if (!mounted) return;
    setState(() => _probeMsg = cached == null ? null : _probeText(cached));
  }

  Future<void> _probe({bool pop = false, bool regenerate = false}) async {
    final s = widget.settings;
    if (s.apiKey.trim().isEmpty) {
      if (pop) Navigator.pop(context, regenerate ? 'generate' : 'saved');
      return;
    }
    setState(() => _probing = true);
    final res = await probeThinking(s.baseUrl, s.apiKey, s.model, s.thinking);
    if (res != null) await Store.setProbeCache(_probeKey(), res);
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probeMsg = res == null ? '探测失败（不影响使用）' : _probeText(res);
    });
    if (pop) Navigator.pop(context, regenerate ? 'generate' : 'saved');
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
    s.thinking = _thinking;
    await Store.save(s);
    if (!mounted) return;
    // 保存后自动探测一次「思考」是否真的生效/关闭，再返回
    await _probe(pop: true, regenerate: regenerate);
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
          _field('API Key', _key, obscure: !_showKey, hint: 'sk-…'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() => _showKey = !_showKey),
              child: Text(_showKey ? '隐藏' : '显示', style: sans(12, color: C.accent)),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: Text('模型', style: sans(12.5, w: FontWeight.w600, color: C.inkSec))),
              if (_models.isNotEmpty)
                TextButton(
                  onPressed: () => _pickModel(_models),
                  child: Text('从 ${_models.length} 个模型里选', style: sans(12, w: FontWeight.w500, color: C.accent)),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(child: _field('', _model, hint: '填好 Key 后点右边「获取模型」')),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: C.accent,
                  side: const BorderSide(color: C.accent),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _modelsBusy ? null : _fetchModels,
                child: Text(_modelsBusy ? '获取中…' : '获取模型', style: sans(13, w: FontWeight.w600, color: C.accent)),
              ),
            ],
          ),
          if (_modelsMsg != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_modelsMsg!, style: sans(12, color: C.accent, h: 1.5)),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('开启思考（更慢、更贵）', style: sans(13.5, w: FontWeight.w600, color: C.ink)),
                      const SizedBox(height: 2),
                      Text('默认关：约 30–45 秒出结果。开：模型先想再写，会先显示「正在思考…」；如果某天点评数字对不上或 JSON 不合法，再来开它重试。开启后会自动依次尝试 reasoning_effort / thinking / enable_thinking / chat_template_kwargs 四种参数格式。',
                          style: sans(11.5, color: C.inkSec, h: 1.55)),
                    ],
                  ),
                ),
                Switch(
                  value: _thinking,
                  onChanged: (v) {
                    setState(() {
                      _thinking = v;
                      _probeMsg = null;
                    });
                    _loadProbeCache();
                  },
                  activeThumbColor: Colors.white,
                  activeTrackColor: C.accent,
                ),
              ],
            ),
          ),
          if (_probing)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('正在探测这个模型会不会思考…', style: sans(12, color: C.inkSec)),
            )
          else if (_probeMsg != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_probeMsg!, style: sans(12, color: _probeMsg!.startsWith('✓') ? C.down : C.accent, h: 1.5)),
            ),
          const SizedBox(height: 12),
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
          if (widget.sources.isNotEmpty) ...[
            const SizedBox(height: 22),
            _section('数据来源'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: widget.sources
                  .map((x) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: C.bgSec,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: C.border),
                        ),
                        child: Text(x, style: sans(11.5, color: C.inkSec)),
                      ))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _fetchModels() async {
    final base = _baseUrl.text.trim().isEmpty ? kDefaultBaseUrl : _baseUrl.text.trim();
    final key = _key.text.trim();
    if (key.isEmpty) {
      setState(() => _modelsMsg = '先在下面填 API Key，再点「获取模型」');
      return;
    }
    setState(() {
      _modelsBusy = true;
      _modelsMsg = null;
    });
    final res = await fetchModels(base, key);
    if (!mounted) return;
    setState(() {
      _modelsBusy = false;
      _models = res.models;
      _modelsMsg = res.error ?? '拿到 ${res.models.length} 个模型，点上面那行或下面列表选一个';
    });
    if (res.models.isNotEmpty) {
      await _pickModel(res.models);
    }
  }

  Future<void> _pickModel(List<String> models) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.bg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.72,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(width: 36, height: 4, decoration: BoxDecoration(color: C.borderDark, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Row(
                  children: [
                    Text('选择模型', style: serif(18, w: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Text('共 ${models.length} 个', style: sans(12, color: C.inkLight)),
                    const Spacer(),
                    TextButton(onPressed: () => Navigator.pop(ctx), child: Text('取消', style: sans(13, color: C.inkSec))),
                  ],
                ),
              ),
              const Divider(height: 1, color: C.border),
              Expanded(
                child: ListView.separated(
                  itemCount: models.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: C.border),
                  itemBuilder: (_, i) {
                    final m = models[i];
                    final sel = m == _model.text.trim();
                    return ListTile(
                      dense: true,
                      title: Text(m, style: mono(13.5, w: sel ? FontWeight.w700 : FontWeight.w500, color: sel ? C.accent : C.ink)),
                      trailing: sel ? const Icon(Icons.check, size: 18, color: C.accent) : null,
                      onTap: () => Navigator.pop(ctx, m),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    if (chosen != null && mounted) {
      setState(() {
        _model.text = chosen;
        _modelsMsg = '已选：$chosen';
      });
    }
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
            if (label.isNotEmpty) ...[
              Text(label, style: sans(12.5, w: FontWeight.w600, color: C.inkSec)),
              const SizedBox(height: 6),
            ],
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
