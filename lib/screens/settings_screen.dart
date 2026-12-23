import 'package:flutter/material.dart';

import '../nvidia_defaults.dart';
import '../services/nvidia_api_service.dart';
import '../services/settings_service.dart';
import '../theme/hud_theme.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/update_service.dart';
import '../widgets/access_checklist.dart';
import 'speed_test_screen.dart';

class SettingsScreen extends StatefulWidget {
  final SettingsService settingsService;
  final Future<void> Function(String)? preview;
  final VoidCallback? onSettingsChanged;

  const SettingsScreen({
    super.key,
    required this.settingsService,
    this.onSettingsChanged,
    this.preview,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _previewing = false;
  bool _ready = false;
  double _gain = 1, _pace = kDefaultSpeechSpeed;
  final _name = TextEditingController();
  final _apiKeyCtl = TextEditingController();
  final _baseUrlCtl = TextEditingController();
  final _modelCtl = TextEditingController();
  final _tempCtl = TextEditingController();
  final _topPCtl = TextEditingController();
  final _maxTokensCtl = TextEditingController();
  final _extraFieldsCtl = TextEditingController();
  final _systemPromptCtl = TextEditingController();
  final _maxTurnsCtl = TextEditingController();

  // Voice controllers & state
  final _fishApiKeyCtl = TextEditingController();
  final _fishVoiceIdCtl = TextEditingController();
  final _fishModelCtl = TextEditingController();
  final _sttLangCtl = TextEditingController();
  final _fishDailyCapCtl = TextEditingController();
  final _fastModelCtl = TextEditingController();
  final _deepModelCtl = TextEditingController();
  String _routingMode = 'auto';
  bool _obscureFishKey = true;
  bool _speakReplies = true;
  bool _fallbackToPhoneVoice = true;
  bool _preferOfflineRecognition = false;
  int _fishUsageToday = 0;
  int _fishUsageTotal = 0;

  String _provider = 'nvidia';
  bool _obscureApiKey = true;
  bool _testingConnection = false;
  String? _connectionStatus;
  bool _connectionSuccess = false;
  bool _loadingModels = false;

  String _appVersion = '';
  bool _checkingUpdate = false;
  String? _updateStatus;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _appVersion = 'v${info.version}');
    } catch (_) {
      // Version is cosmetic; its absence must not break Settings.
    }
  }

  Future<void> _checkForUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateStatus = null;
    });

    final service = UpdateService(
      currentVersion: () async => (await PackageInfo.fromPlatform()).version,
    );
    final update = await service.check();
    service.dispose();
    if (!mounted) return;

    setState(() {
      _checkingUpdate = false;
      _updateStatus = service.checkFailed
          ? 'Could not reach GitHub. Try again later.'
          : update == null
              ? 'You are on the latest version.'
              : null;
    });
    if (update != null) _offerUpdate(update);
  }

  Future<void> _offerUpdate(AvailableUpdate update) async {
    final mb = update.sizeBytes == null
        ? ''
        : ' (${(update.sizeBytes! / 1048576).round()} MB)';

    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HudTheme.bgRaised,
        title: Text('${update.version} available',
            style: const TextStyle(color: HudTheme.textPrimary, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are on v${update.currentVersion}.',
              style:
                  const TextStyle(color: HudTheme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 10),
            // Worth stating plainly: the usual fear with a sideloaded app is
            // that updating means starting over. It does not, because every
            // build carries the same signature.
            const Text(
              'Installing over the current version keeps your API keys and '
              'conversation history.',
              style: TextStyle(color: HudTheme.textMuted, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Later',
                style: TextStyle(color: HudTheme.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Download$mb',
                style: const TextStyle(color: HudTheme.cyan)),
          ),
        ],
      ),
    );

    if (go != true) return;
    final uri = Uri.parse(update.apkUrl);
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open ${update.apkUrl}')),
      );
    }
  }

  Future<void> _loadSettings() async {
    final gain = await widget.settingsService.getVolume();
    final pace = await widget.settingsService.getSpeechSpeed();
    final name = await widget.settingsService.getAddress();
    final apiKey = await widget.settingsService.getApiKey();
    final provider = await widget.settingsService.getProvider();
    final baseUrl = await widget.settingsService.getBaseUrl();
    final model = await widget.settingsService.getModel();
    final temp = await widget.settingsService.getTemperature();
    final topP = await widget.settingsService.getTopP();
    final maxTok = await widget.settingsService.getMaxTokens();
    final extra = await widget.settingsService.getExtraFields();
    final prompt = await widget.settingsService.getSystemPrompt();
    final maxTurns = await widget.settingsService.getMaxTurns();
    final fishKey = await widget.settingsService.getFishApiKey();
    final fishVoice = await widget.settingsService.getFishVoiceId();
    final fishModel = await widget.settingsService.getFishModel();
    final speakReplies = await widget.settingsService.getSpeakReplies();
    final fallback = await widget.settingsService.getFallbackToPhoneVoice();
    final sttLang = await widget.settingsService.getSttLanguage();
    final preferOffline =
        await widget.settingsService.getPreferOfflineRecognition();
    final fishCap = await widget.settingsService.getFishDailyCap();
    final usageToday = await widget.settingsService.getFishUsageToday();
    final usageTotal = await widget.settingsService.getFishUsageTotal();
    final routingMode = await widget.settingsService.getRoutingMode();
    final fastModel = await widget.settingsService.getFastModel();
    final deepModel = await widget.settingsService.getDeepModel();

    if (!mounted) return;
    setState(() {
      _ready = true;
      _gain = gain;
      _pace = pace;
      _name.text = name;
      _apiKeyCtl.text = apiKey;
      _provider = provider;
      _baseUrlCtl.text = baseUrl;
      _modelCtl.text = provider == 'nvidia' && routingMode != 'manual'
          ? (routingMode == 'deep' ? deepModel : fastModel)
          : model;
      _tempCtl.text = temp.toString();
      _topPCtl.text = topP.toString();
      _maxTokensCtl.text = maxTok.toString();
      _extraFieldsCtl.text = extra;
      _systemPromptCtl.text = prompt;
      _maxTurnsCtl.text = maxTurns.toString();
      _fishApiKeyCtl.text = fishKey;
      _fishVoiceIdCtl.text = fishVoice;
      _fishModelCtl.text = fishModel;
      _speakReplies = speakReplies;
      _fallbackToPhoneVoice = fallback;
      _sttLangCtl.text = sttLang;
      _preferOfflineRecognition = preferOffline;
      _fishDailyCapCtl.text = fishCap > 0 ? fishCap.toString() : '';
      _fishUsageToday = usageToday;
      _fishUsageTotal = usageTotal;
      _routingMode = routingMode;
      _fastModelCtl.text = fastModel;
      _deepModelCtl.text = deepModel;
    });
  }

  Future<void> _openKeyPage(String url) async {
    try {
      if (await launchUrl(Uri.parse(url),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open $url')));
    }
  }

  Future<void> _saveSettings() async {
    if (!_ready) return;
    await widget.settingsService.setBaseUrl(_baseUrlCtl.text);
    await widget.settingsService.setModel(_modelCtl.text);
    await widget.settingsService
        .setTemperature(double.tryParse(_tempCtl.text) ?? kDefaultTemperature);
    await widget.settingsService
        .setTopP(double.tryParse(_topPCtl.text) ?? kDefaultTopP);
    await widget.settingsService
        .setMaxTokens(int.tryParse(_maxTokensCtl.text) ?? kDefaultMaxTokens);
    await widget.settingsService.setExtraFields(_extraFieldsCtl.text);
    await widget.settingsService.setSystemPrompt(_systemPromptCtl.text);
    await widget.settingsService
        .setMaxTurns(int.tryParse(_maxTurnsCtl.text) ?? 8);

    await widget.settingsService.setFishVoiceId(_fishVoiceIdCtl.text);
    await widget.settingsService.setFishModel(_fishModelCtl.text);
    await widget.settingsService.setSpeakReplies(_speakReplies);
    await widget.settingsService.setFallbackToPhoneVoice(_fallbackToPhoneVoice);
    await widget.settingsService.setSttLanguage(_sttLangCtl.text);
    await widget.settingsService
        .setPreferOfflineRecognition(_preferOfflineRecognition);
    await widget.settingsService
        .setFishDailyCap(int.tryParse(_fishDailyCapCtl.text) ?? 0);
    await widget.settingsService.setRoutingMode(_routingMode);
    await widget.settingsService.setFastModel(_fastModelCtl.text);
    await widget.settingsService.setDeepModel(_deepModelCtl.text);
    widget.onSettingsChanged?.call();
  }

  Future<void> _testConnection() async {
    await _saveSettings();
    final key = _apiKeyCtl.text.trim();
    if (key.isEmpty) {
      setState(() {
        _connectionStatus = 'API key is required to test connection.';
        _connectionSuccess = false;
      });
      return;
    }

    setState(() {
      _testingConnection = true;
      _connectionStatus = null;
    });

    final api = NvidiaApiService();
    try {
      final elapsed = await api.testConnection(
        model: _provider == 'nvidia' && _routingMode != 'manual'
            ? (_routingMode == 'deep' ? _deepModelCtl.text : _fastModelCtl.text)
            : _modelCtl.text,
        apiKey: key,
        baseUrl: _baseUrlCtl.text,
      );
      if (!mounted) return;
      setState(() {
        _connectionSuccess = true;
        _connectionStatus =
            'Connected successfully! TTFT: ${elapsed.inMilliseconds} ms';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connectionSuccess = false;
        _connectionStatus = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      api.dispose();
      if (mounted) setState(() => _testingConnection = false);
    }
  }

  Future<void> _loadModels() async {
    await _saveSettings();
    final key = _apiKeyCtl.text.trim();
    if (key.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an API key first.')),
      );
      return;
    }

    setState(() => _loadingModels = true);
    final api = NvidiaApiService();
    try {
      var models = await api.listModels(
        apiKey: key,
        baseUrl: _baseUrlCtl.text,
      );
      if (_provider == 'nvidia') {
        final candidates =
            [kDefaultFastModel, kDefaultDeepModel].where(models.contains);
        final results = await Future.wait(candidates.map((id) async {
          final probe = NvidiaApiService();
          try {
            await probe
                .streamChat(
                    apiKey: key,
                    baseUrl: _baseUrlCtl.text,
                    model: id,
                    maxTokens: 64,
                    messages: [
                      ChatMessage(role: 'user', content: 'Say OK only.')
                    ])
                .firstWhere((t) => !t.isReasoning && t.text.trim().isNotEmpty)
                .timeout(const Duration(seconds: 8));
            return id;
          } catch (_) {
            return null;
          } finally {
            probe.dispose();
          }
        }));
        models = results.whereType<String>().toList();
      }
      if (!mounted) return;
      if (models.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('No responsive chat models found. Try again shortly.')),
        );
        return;
      }
      _showModelPicker(models);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      api.dispose();
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  void _showModelPicker(List<String> models) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: HudTheme.bg1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: HudTheme.textMuted,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'SELECT MODEL',
                  style: TextStyle(
                    color: HudTheme.cyan,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: models.length,
                  itemBuilder: (ctx, i) {
                    final m = models[i];
                    final isDefault = m == kDefaultFastModel;
                    return ListTile(
                      title: Text(
                        m,
                        style: TextStyle(
                          fontSize: 13,
                          color:
                              isDefault ? HudTheme.cyan : HudTheme.textPrimary,
                          fontWeight:
                              isDefault ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      trailing: isDefault
                          ? const Text(
                              'DEFAULT',
                              style: TextStyle(
                                  color: HudTheme.orange,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold),
                            )
                          : null,
                      onTap: () {
                        setState(() {
                          _modelCtl.text = m;
                          if (_provider == 'nvidia') _routingMode = 'manual';
                        });
                        _saveSettings();
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _resetSystemPrompt() async {
    await widget.settingsService.resetSystemPrompt();
    setState(() => _systemPromptCtl.text = kDefaultSystemPrompt);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Persona prompt reset to default J.A.R.V.I.S. voice tone.')),
      );
    }
  }

  Future<void> _confirmClearAllData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HudTheme.bgRaised,
        title: const Text('Clear All Data?'),
        content: const Text(
          'This will permanently delete your stored API key, chat history, and all custom settings.',
          style: TextStyle(color: HudTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL',
                style: TextStyle(color: HudTheme.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CLEAR ALL',
                style: TextStyle(color: HudTheme.danger)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await widget.settingsService.clearAllData();
      await _loadSettings();
      widget.onSettingsChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'All keys, settings, and conversation history cleared.')),
        );
      }
    }
  }

  @override
  void dispose() {
    _apiKeyCtl.dispose();
    _baseUrlCtl.dispose();
    _modelCtl.dispose();
    _tempCtl.dispose();
    _topPCtl.dispose();
    _maxTokensCtl.dispose();
    _extraFieldsCtl.dispose();
    _systemPromptCtl.dispose();
    _maxTurnsCtl.dispose();
    _fishApiKeyCtl.dispose();
    _fishVoiceIdCtl.dispose();
    _fishModelCtl.dispose();
    _sttLangCtl.dispose();
    _fishDailyCapCtl.dispose();
    _name.dispose();
    _fastModelCtl.dispose();
    _deepModelCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          // The speed test is a diagnostic, not a destination — it belongs
          // here rather than taking a third of the app's navigation.
          if (_provider == "nvidia")
            IconButton(
              icon: const Icon(Icons.speed_outlined,
                  color: HudTheme.textSecondary),
              tooltip: 'Model speed test',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      SpeedTestScreen(settingsService: widget.settingsService),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          const ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: Icon(Icons.verified_user_outlined),
            title: Text('Permissions'),
            subtitle: Text('Microphone, calendar and location'),
            children: [AccessChecklist()],
          ),
          const SizedBox(height: 16),
          // Section: Provider Selection
          _buildSectionHeader('SERVICE PROVIDER'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: HudTheme.bgRaised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: HudTheme.borderSubtle),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _provider,
                dropdownColor: HudTheme.bgRaised,
                isExpanded: true,
                items: [
                  for (final p in kChatProviders)
                    DropdownMenuItem(value: p.id, child: Text(p.label)),
                ],
                onChanged: (val) async {
                  if (val == null || val == _provider) return;
                  setState(() => _ready = false);
                  final cfg = widget.settingsService;
                  final chosen = providerById(val);
                  await cfg.setProvider(val);
                  await cfg.setBaseUrl(chosen.baseUrl);
                  await cfg.setModel(chosen.defaultModel);
                  await cfg.setExtraFields(chosen.extraFields);
                  if (mounted) await _loadSettings();
                },
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Section: API Key
          _buildSectionHeader('API CREDENTIALS'),
          TextField(
            controller: _apiKeyCtl,
            obscureText: _obscureApiKey,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: widget.settingsService.setApiKey,
            decoration: InputDecoration(
              labelText: 'API Key',
              hintText: 'Provider API key',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureApiKey ? Icons.visibility_off : Icons.visibility,
                  color: HudTheme.cyan,
                  size: 20,
                ),
                onPressed: () =>
                    setState(() => _obscureApiKey = !_obscureApiKey),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _fishApiKeyCtl,
            obscureText: _obscureFishKey,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: widget.settingsService.setFishApiKey,
            decoration: InputDecoration(
              labelText: 'Fish Audio API Key',
              hintText: 'Enter Fish Audio key for neural voice...',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureFishKey ? Icons.visibility_off : Icons.visibility,
                  color: HudTheme.cyan,
                  size: 20,
                ),
                onPressed: () =>
                    setState(() => _obscureFishKey = !_obscureFishKey),
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
              'Choose a hosted provider and enter both keys. Changes save automatically.',
              style: TextStyle(fontSize: 12, color: HudTheme.textSecondary)),
          const SizedBox(height: 6),
          Wrap(spacing: 10, children: [
            if (providerById(_provider).keyUrl.isNotEmpty)
              TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 16),
                  onPressed: () => _openKeyPage(providerById(_provider).keyUrl),
                  label: Text(
                      'Get ${providerById(_provider).label.split(" (").first} key')),
            TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                onPressed: () =>
                    _openKeyPage('https://fish.audio/app/developers/api-keys/'),
                label: const Text('Get Fish Audio key')),
          ]),
          const SizedBox(height: 12),

          // The endpoint is the app's job, not the operator's: a preset already
          // knows where to call, so only Custom asks for a URL.
          if (providerById(_provider).isCustom)
            TextField(
              controller: _baseUrlCtl,
              onChanged: (_) => _saveSettings(),
              decoration: const InputDecoration(
                labelText: 'Base URL',
                helperText: 'Any OpenAI-compatible /chat/completions endpoint',
              ),
            )
          else
            Row(
              children: [
                const Icon(Icons.link, size: 13, color: HudTheme.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _baseUrlCtl.text.trim().isEmpty
                        ? providerById(_provider).baseUrl
                        : _baseUrlCtl.text.trim(),
                    style: const TextStyle(
                        color: HudTheme.textMuted, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 12),

          // Test Connection button
          ElevatedButton.icon(
            onPressed: _testingConnection ? null : _testConnection,
            icon: _testingConnection
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: HudTheme.cyan),
                  )
                : const Icon(Icons.cable, size: 18),
            label: Text(_testingConnection ? 'TESTING...' : 'TEST CONNECTION'),
          ),
          if (_connectionStatus != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _connectionSuccess
                    ? HudTheme.good.withValues(alpha: 0.1)
                    : HudTheme.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _connectionSuccess ? HudTheme.good : HudTheme.danger,
                  width: 0.8,
                ),
              ),
              child: Text(
                _connectionStatus!,
                style: TextStyle(
                  color: _connectionSuccess ? HudTheme.good : HudTheme.danger,
                  fontSize: 12,
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),

          _buildSectionHeader('SPEECH & ADDRESS'),
          Text('Voice volume   ${(_gain * 100).round()}%'),
          Slider(
              value: _gain,
              min: 0,
              max: 2,
              divisions: 40,
              label: '${(_gain * 100).round()}%',
              onChanged: (v) => setState(() => _gain = v),
              onChangeEnd: widget.settingsService.setVolume),
          if (_gain > 1)
            const Text('Boost applies to PCM playback. Loud peaks are limited.',
                style: TextStyle(fontSize: 12, color: HudTheme.orange)),
          Text('Speaking rate   ${_pace.toStringAsFixed(2)}×'),
          Slider(
              value: _pace,
              min: kMinSpeechSpeed,
              max: kMaxSpeechSpeed,
              divisions: 30,
              onChanged: (v) => setState(() => _pace = v),
              onChangeEnd: widget.settingsService.setSpeechSpeed),
          DropdownButtonFormField<String>(
              initialValue: _sttLangCtl.text,
              decoration: const InputDecoration(
                  labelText: 'Listening and speaking language'),
              items: [
                for (final entry in speechLanguages.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                if (!speechLanguages.containsKey(_sttLangCtl.text))
                  DropdownMenuItem(
                      value: _sttLangCtl.text, child: Text(_sttLangCtl.text))
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() => _sttLangCtl.text = v);
                  widget.settingsService.setSttLanguage(v);
                }
              }),
          const Text(
              'Fish Audio uses your voice ID for all three languages. Preview Tamil and Malayalam to check pronunciation.',
              style: TextStyle(fontSize: 12, color: HudTheme.textSecondary)),
          if (widget.preview != null)
            TextButton.icon(
                onPressed: _previewing
                    ? null
                    : () async {
                        setState(() => _previewing = true);
                        try {
                          await widget.preview!(switch (_sttLangCtl.text) {
                            'ta-IN' =>
                              'வணக்கம். உங்களுக்கு என்ன உதவி வேண்டும்?',
                            'ml-IN' => 'നമസ്കാരം. ഞാൻ എങ്ങനെ സഹായിക്കട്ടെ?',
                            _ => 'Good evening. How may I help?'
                          });
                        } finally {
                          if (mounted) setState(() => _previewing = false);
                        }
                      },
                icon: const Icon(Icons.volume_up_outlined),
                label: Text(_previewing ? 'Playing…' : 'Preview voice')),
          const SizedBox(height: 14),
          TextField(
              controller: _name,
              onChanged: widget.settingsService.setAddress,
              maxLength: 36,
              decoration: const InputDecoration(
                  labelText: 'Call me',
                  helperText: 'Leave blank to skip honorifics')),
          // Section: Model Configuration
          _buildSectionHeader('MODEL CONFIGURATION'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _modelCtl,
                  readOnly: _provider == 'nvidia',
                  onTap: _provider == 'nvidia' && !_loadingModels
                      ? _loadModels
                      : null,
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'Model ID',
                    helperText: 'Refresh checks NVIDIA with two short prompts.',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: _loadingModels
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: HudTheme.cyan),
                      )
                    : const Icon(Icons.sync, color: HudTheme.cyan),
                tooltip: 'Load models from server',
                onPressed: _loadingModels ? null : _loadModels,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Dynamic Model Routing (Single Key)
          if (_provider == 'nvidia') ...[
            _buildSectionHeader('NVIDIA ROUTING'),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: HudTheme.bgRaised,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: HudTheme.borderSubtle),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _routingMode,
                  dropdownColor: HudTheme.bgRaised,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                        value: 'manual', child: Text('Selected model only')),
                    DropdownMenuItem(
                      value: 'auto',
                      child: Text('Auto (Smart Route - Recommended)'),
                    ),
                    DropdownMenuItem(
                      value: 'fast',
                      child: Text('Lightning'),
                    ),
                    DropdownMenuItem(
                      value: 'deep',
                      child: Text('Ultra'),
                    ),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() {
                      _routingMode = val;
                      if (val != 'manual') {
                        _modelCtl.text = val == 'deep'
                            ? _deepModelCtl.text
                            : _fastModelCtl.text;
                      }
                    });
                    _saveSettings();
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          // Temperature & Top P
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _tempCtl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'Temperature',
                    helperText: 'Desktop: 0.5',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _topPCtl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'top_p',
                    helperText: 'Desktop: 0.9',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Max tokens & History Turns
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _maxTokensCtl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'max_tokens',
                    helperText: 'Desktop: 4096',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _maxTurnsCtl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'History Turns',
                    helperText: 'Default: 8 turns',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Extra Request Fields (JSON)
          TextField(
            controller: _extraFieldsCtl,
            maxLines: 3,
            onChanged: (_) => _saveSettings(),
            decoration: const InputDecoration(
              labelText: 'Extra request fields (JSON)',
              helperText:
                  'Desktop sends: {"chat_template_kwargs":{"thinking":false}}',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 20),

          // Section: Persona / System Prompt
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionHeader('PERSONA / SYSTEM PROMPT'),
              TextButton(
                onPressed: _resetSystemPrompt,
                child: const Text('Reset to default',
                    style: TextStyle(color: HudTheme.orange, fontSize: 11)),
              ),
            ],
          ),
          TextField(
            controller: _systemPromptCtl,
            maxLines: 5,
            onChanged: (_) => _saveSettings(),
            decoration: const InputDecoration(
              labelText: 'Voice-style Persona',
              helperText: 'Sent as messages[0] with role "system".',
            ),
          ),
          const SizedBox(height: 24),

          // Section: Voice Configuration
          const ExpansionTile(
            title: Text('Tools and example commands'),
            children: [
              ListTile(
                  title: Text('Weather in Coimbatore · Weather here'),
                  subtitle: Text(
                      'Current conditions from Open-Meteo. Local weather asks before sharing approximate location.')),
              ListTile(
                  title: Text('My agenda today · Add event Team lunch'),
                  subtitle: Text(
                      'Agenda stays on your phone. Review dates and save new events in Calendar.')),
              ListTile(
                  title: Text(
                      'Search the web for train times · Wikipedia Chennai'),
                  subtitle: Text(
                      'Jarvis speaks a summary and shows the sources. Tap a source to read more.')),
              ListTile(
                  title: Text('Navigate to Kochi · Where am I?'),
                  subtitle: Text('Open directions or a map in Google Maps.')),
            ],
          ),
          _buildSectionHeader('VOICE CONFIGURATION'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _fishVoiceIdCtl,
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'Voice ID',
                    helperText: 'Blank uses the JARVIS voice',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _fishModelCtl,
                  onChanged: (_) => _saveSettings(),
                  decoration: const InputDecoration(
                    labelText: 'Model',
                    helperText: 'Desktop: s2.1-pro-free',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Speak replies',
                style: TextStyle(color: HudTheme.textPrimary, fontSize: 14)),
            subtitle: const Text('Automatically synthesize spoken responses',
                style: TextStyle(color: HudTheme.textSecondary, fontSize: 12)),
            value: _speakReplies,
            activeThumbColor: HudTheme.cyan,
            onChanged: (v) {
              setState(() => _speakReplies = v);
              _saveSettings();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Fall back to phone voice if Fish fails',
                style: TextStyle(color: HudTheme.textPrimary, fontSize: 14)),
            subtitle: const Text(
                'Uses Android system TTS if Fish Audio key is missing, empty, or exhausted',
                style: TextStyle(color: HudTheme.textSecondary, fontSize: 12)),
            value: _fallbackToPhoneVoice,
            activeThumbColor: HudTheme.cyan,
            onChanged: (v) {
              setState(() => _fallbackToPhoneVoice = v);
              _saveSettings();
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Prefer offline recognition',
                style: TextStyle(color: HudTheme.textPrimary, fontSize: 14)),
            subtitle: const Text(
              'On-device recognition keeps audio on the phone; otherwise Android may send audio to Google speech service.',
              style: TextStyle(color: HudTheme.textSecondary, fontSize: 12),
            ),
            value: _preferOfflineRecognition,
            activeThumbColor: HudTheme.cyan,
            onChanged: (v) {
              setState(() => _preferOfflineRecognition = v);
              _saveSettings();
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _fishDailyCapCtl,
            keyboardType: TextInputType.number,
            onChanged: (_) => _saveSettings(),
            decoration: const InputDecoration(
              labelText: 'Daily Character Cap (0 = Unlimited)',
              helperText:
                  'Protects Fish Audio credits by switching to phone voice when exceeded',
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: HudTheme.bgRaised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: HudTheme.borderSubtle),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Fish Audio Usage:',
                  style: TextStyle(color: HudTheme.textSecondary, fontSize: 12),
                ),
                Text(
                  'Today: $_fishUsageToday chars  |  Total: $_fishUsageTotal chars',
                  style: const TextStyle(
                    color: HudTheme.cyan,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),

          _buildSectionHeader('ABOUT'),
          Row(
            children: [
              Expanded(
                child: Text(
                  _appVersion.isEmpty
                      ? 'J.A.R.V.I.S. Mobile'
                      : 'J.A.R.V.I.S. Mobile $_appVersion',
                  style: const TextStyle(
                      color: HudTheme.textSecondary, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: _checkingUpdate ? null : _checkForUpdate,
                child: Text(
                  _checkingUpdate ? 'Checking…' : 'Check for updates',
                  style: const TextStyle(color: HudTheme.cyan, fontSize: 12),
                ),
              ),
            ],
          ),
          if (_updateStatus != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _updateStatus!,
                style: const TextStyle(color: HudTheme.textMuted, fontSize: 11),
              ),
            ),
          const SizedBox(height: 24),

          // Clear All Data Button
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: HudTheme.danger,
              side: const BorderSide(color: HudTheme.danger, width: 0.8),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: _confirmClearAllData,
            icon: const Icon(Icons.delete_forever, size: 18),
            label: const Text('CLEAR ALL DATA & KEYS'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: HudTheme.cyan,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}
