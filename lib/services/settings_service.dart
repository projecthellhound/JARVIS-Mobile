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
