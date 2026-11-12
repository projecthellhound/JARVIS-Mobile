import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../nvidia_defaults.dart';

/// Models a chat message stored locally.
class ChatMessage {
  final String role; // 'user' or 'assistant'
  final String content;
  final DateTime timestamp;

  ChatMessage({
    required this.role,
    required this.content,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        'timestamp': timestamp.toIso8601String(),
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        role: json['role'] as String? ?? 'user',
        content: json['content'] as String? ?? '',
        timestamp: json['timestamp'] != null
            ? DateTime.tryParse(json['timestamp'] as String)
            : null,
      );
}

class SettingsService {
  static const String _keyApiKey = 'nvidia_api_key';
  static const String _keyFishApiKey = 'fish_audio_api_key';
  static const String _prefProvider = 'provider_type';
  static const String _prefBaseUrl = 'base_url';
  static const String _prefModel = 'selected_model';
  static const String _prefTemperature = 'temperature';
  static const String _prefTopP = 'top_p';
  static const String _prefMaxTokens = 'max_tokens';
  static const String _prefExtraFields = 'extra_request_fields';
  static const String _prefSystemPrompt = 'system_prompt';
  static const String _prefMaxTurns = 'max_history_turns';
  static const String _prefChatHistory = 'chat_history_json';

  // Voice & Speech synthesis preferences
  static const String _prefFishVoiceId = 'fish_voice_id';
  static const String _prefFishModel = 'fish_model';
  static const String _prefSpeakReplies = 'speak_replies';
  static const String _prefFallbackToPhoneVoice = 'fallback_to_phone_voice';
  static const String _prefSttLanguage = 'stt_language';
  static const String _prefPreferOfflineRecognition = 'prefer_offline_recognition';
  static const String _prefFishUsageToday = 'fish_usage_today';
  static const String _prefFishUsageDate = 'fish_usage_date';
  static const String _prefFishUsageTotal = 'fish_usage_total';
  static const String _prefFishDailyCap = 'fish_daily_cap';

  // Model routing preferences
  static const String _prefRoutingMode = 'routing_mode';
  static const String _prefFastModel = 'fast_model';
  static const String _prefDeepModel = 'deep_model';

  final FlutterSecureStorage _secureStorage;
  SharedPreferences? _prefs;

  SettingsService({
    FlutterSecureStorage? secureStorage,
    SharedPreferences? prefs,
  })  : _secureStorage = secureStorage ?? const FlutterSecureStorage(),
        _prefs = prefs;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  // ── Secure API Key ─────────────────────────────────────────

  Future<String> getApiKey() async {
    try {
      return await _secureStorage.read(key: _keyApiKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> setApiKey(String key) async {
    await _secureStorage.write(key: _keyApiKey, value: key.trim());
  }

  // ── Fish Audio API Key ─────────────────────────────────────

  Future<String> getFishApiKey() async {
    try {
      return await _secureStorage.read(key: _keyFishApiKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> setFishApiKey(String key) async {
    await _secureStorage.write(key: _keyFishApiKey, value: key.trim());
  }

  // ── Voice & Speech Preferences ─────────────────────────────

  Future<String> getFishVoiceId() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefFishVoiceId) ?? kDefaultFishVoiceId;
  }

  Future<void> setFishVoiceId(String id) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefFishVoiceId, id.trim());
  }

  Future<String> getFishModel() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefFishModel) ?? kDefaultFishModel;
  }

  Future<void> setFishModel(String model) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefFishModel, model.trim());
  }

  Future<bool> getSpeakReplies() async {
    final prefs = await _getPrefs();
    return prefs.getBool(_prefSpeakReplies) ?? true;
  }

  Future<void> setSpeakReplies(bool speak) async {
    final prefs = await _getPrefs();
    await prefs.setBool(_prefSpeakReplies, speak);
  }

  Future<bool> getFallbackToPhoneVoice() async {
    final prefs = await _getPrefs();
    return prefs.getBool(_prefFallbackToPhoneVoice) ?? true;
  }

  Future<void> setFallbackToPhoneVoice(bool fallback) async {
    final prefs = await _getPrefs();
    await prefs.setBool(_prefFallbackToPhoneVoice, fallback);
  }

  Future<String> getSttLanguage() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefSttLanguage) ?? 'en-US';
  }

  Future<void> setSttLanguage(String lang) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefSttLanguage, lang.trim());
  }

  Future<bool> getPreferOfflineRecognition() async {
    final prefs = await _getPrefs();
    return prefs.getBool(_prefPreferOfflineRecognition) ?? false;
  }

  Future<void> setPreferOfflineRecognition(bool offline) async {
    final prefs = await _getPrefs();
    await prefs.setBool(_prefPreferOfflineRecognition, offline);
  }

  Future<int> getFishDailyCap() async {
    final prefs = await _getPrefs();
    return prefs.getInt(_prefFishDailyCap) ?? 0;
  }

  Future<void> setFishDailyCap(int cap) async {
    final prefs = await _getPrefs();
    await prefs.setInt(_prefFishDailyCap, cap);
  }

  Future<int> getFishUsageToday() async {
    final prefs = await _getPrefs();
    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    final savedDate = prefs.getString(_prefFishUsageDate);
    if (savedDate != todayStr) {
      await prefs.setString(_prefFishUsageDate, todayStr);
      await prefs.setInt(_prefFishUsageToday, 0);
      return 0;
    }
    return prefs.getInt(_prefFishUsageToday) ?? 0;
  }

  Future<int> getFishUsageTotal() async {
    final prefs = await _getPrefs();
    return prefs.getInt(_prefFishUsageTotal) ?? 0;
  }

  Future<void> recordFishUsage(int chars) async {
    if (chars <= 0) return;
    final prefs = await _getPrefs();
    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    final savedDate = prefs.getString(_prefFishUsageDate);
    var todayUsage = prefs.getInt(_prefFishUsageToday) ?? 0;
    if (savedDate != todayStr) {
      await prefs.setString(_prefFishUsageDate, todayStr);
      todayUsage = 0;
    }
    todayUsage += chars;
    final totalUsage = (prefs.getInt(_prefFishUsageTotal) ?? 0) + chars;
    await prefs.setInt(_prefFishUsageToday, todayUsage);
    await prefs.setInt(_prefFishUsageTotal, totalUsage);
  }

  Future<bool> isFishDailyCapReached() async {
    final cap = await getFishDailyCap();
    if (cap <= 0) return false;
    final used = await getFishUsageToday();
    return used >= cap;
  }

  // ── Provider & Base URL ────────────────────────────────────

  Future<String> getProvider() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefProvider) ?? 'nvidia';
  }

  Future<void> setProvider(String provider) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefProvider, provider);
  }

  Future<String> getBaseUrl() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefBaseUrl) ?? kDefaultBaseUrl;
  }

  Future<void> setBaseUrl(String url) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefBaseUrl, url.trim());
  }

  // ── Model & Request Parameters ─────────────────────────────

  Future<String> getModel() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefModel) ?? kDefaultModel;
  }

  Future<void> setModel(String model) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefModel, model.trim());
  }

  // ── Dynamic Model Router ───────────────────────────────────

  Future<String> getRoutingMode() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefRoutingMode) ?? kDefaultRoutingMode;
  }

  Future<void> setRoutingMode(String mode) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefRoutingMode, mode.trim());
  }

  Future<String> getFastModel() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefFastModel) ?? kDefaultFastModel;
  }

  Future<void> setFastModel(String model) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefFastModel, model.trim());
  }

  Future<String> getDeepModel() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefDeepModel) ?? kDefaultDeepModel;
  }

  Future<void> setDeepModel(String model) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefDeepModel, model.trim());
  }

  Future<double> getTemperature() async {
    final prefs = await _getPrefs();
    return prefs.getDouble(_prefTemperature) ?? kDefaultTemperature;
  }

  Future<void> setTemperature(double val) async {
    final prefs = await _getPrefs();
    await prefs.setDouble(_prefTemperature, val);
  }

  Future<double> getTopP() async {
    final prefs = await _getPrefs();
    return prefs.getDouble(_prefTopP) ?? kDefaultTopP;
  }

  Future<void> setTopP(double val) async {
    final prefs = await _getPrefs();
    await prefs.setDouble(_prefTopP, val);
  }

  Future<int> getMaxTokens() async {
    final prefs = await _getPrefs();
    return prefs.getInt(_prefMaxTokens) ?? kDefaultMaxTokens;
  }

  Future<void> setMaxTokens(int val) async {
    final prefs = await _getPrefs();
    await prefs.setInt(_prefMaxTokens, val);
  }

  Future<String> getExtraFields() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefExtraFields) ?? kDefaultExtraFields;
  }

  Future<void> setExtraFields(String json) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefExtraFields, json.trim());
  }

  // ── System Prompt / Persona ────────────────────────────────

  Future<String> getSystemPrompt() async {
    final prefs = await _getPrefs();
    return prefs.getString(_prefSystemPrompt) ?? kDefaultSystemPrompt;
  }

  Future<void> setSystemPrompt(String prompt) async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefSystemPrompt, prompt.trim());
  }

  Future<void> resetSystemPrompt() async {
    final prefs = await _getPrefs();
    await prefs.setString(_prefSystemPrompt, kDefaultSystemPrompt);
  }

  // ── History Turns Limit ────────────────────────────────────

  Future<int> getMaxTurns() async {
    final prefs = await _getPrefs();
    return prefs.getInt(_prefMaxTurns) ?? 8;
  }

  Future<void> setMaxTurns(int turns) async {
    final prefs = await _getPrefs();
    await prefs.setInt(_prefMaxTurns, turns);
  }

  // ── Chat History ───────────────────────────────────────────

  Future<List<ChatMessage>> getHistory() async {
    try {
      final prefs = await _getPrefs();
      final raw = prefs.getString(_prefChatHistory);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => ChatMessage.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHistory(List<ChatMessage> messages) async {
    try {
      final prefs = await _getPrefs();
      final data = messages.map((m) => m.toJson()).toList();
      await prefs.setString(_prefChatHistory, jsonEncode(data));
    } catch (_) {}
  }

  Future<void> clearHistory() async {
    final prefs = await _getPrefs();
    await prefs.remove(_prefChatHistory);
  }

  // ── Wipe All Data ──────────────────────────────────────────

  Future<void> clearAllData() async {
    try {
      await _secureStorage.deleteAll();
      final prefs = await _getPrefs();
      await prefs.clear();
    } catch (_) {}
  }
}
