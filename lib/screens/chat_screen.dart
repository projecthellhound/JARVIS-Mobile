import 'dart:async';
import 'package:flutter/material.dart';

import '../nvidia_defaults.dart';
import '../services/nvidia_api_service.dart';
import '../services/settings_service.dart';
import '../theme/hud_theme.dart';

class ChatScreen extends StatefulWidget {
  final SettingsService settingsService;

  const ChatScreen({
    super.key,
    required this.settingsService,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<ChatMessage> _messages = [];
  final _inputCtl = TextEditingController();
  final _scrollCtl = ScrollController();

  bool _isStreaming = false;
  String _streamBuffer = '';
  StreamSubscription<StreamToken>? _streamSubscription;
  NvidiaApiService? _activeApiService;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final history = await widget.settingsService.getHistory();
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _messages.addAll(history);
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtl.hasClients) {
        _scrollCtl.animateTo(
          _scrollCtl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _inputCtl.text.trim();
    if (text.isEmpty || _isStreaming) return;

    final apiKey = await widget.settingsService.getApiKey();
    if (apiKey.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your NVIDIA API key in Settings first.')),
      );
      return;
    }

    final userMsg = ChatMessage(role: 'user', content: text);
    setState(() {
      _messages.add(userMsg);
      _inputCtl.clear();
      _isStreaming = true;
      _streamBuffer = '';
    });
    _scrollToBottom();

    final baseUrl = await widget.settingsService.getBaseUrl();
    final model = await widget.settingsService.getModel();
    final temp = await widget.settingsService.getTemperature();
    final topP = await widget.settingsService.getTopP();
    final maxTokens = await widget.settingsService.getMaxTokens();
    final extraFields = await widget.settingsService.getExtraFields();
    final systemPrompt = await widget.settingsService.getSystemPrompt();
    final maxTurns = await widget.settingsService.getMaxTurns();

    _activeApiService = NvidiaApiService();
    var currentAnswer = '';
    var inReasoning = false;

    try {
      final stream = _activeApiService!.streamChat(
        apiKey: apiKey,
        messages: _messages,
        baseUrl: baseUrl,
        model: model,
        temperature: temp,
        topP: topP,
        maxTokens: maxTokens,
        extraFieldsJson: extraFields,
        systemPrompt: systemPrompt,
        maxTurns: maxTurns,
      );

      _streamSubscription = stream.listen(
        (token) {
          if (token.isReasoning) {
            // Internal reasoning channel from API
            return;
          }

          // Filter out inline XML reasoning tags (<think>...</think>)
          final delta = token.text;
          if (delta.contains('<think>') || delta.contains('<thinking>') || delta.contains('<reasoning>')) {
            inReasoning = true;
          }

          if (!inReasoning) {
            currentAnswer += delta;
            final cleanDisplay = stripReasoning(currentAnswer);
            setState(() {
              _streamBuffer = cleanDisplay;
            });
            _scrollToBottom();
          }

          if (delta.contains('</think>') || delta.contains('</thinking>') || delta.contains('</reasoning>')) {
            inReasoning = false;
          }
        },
        onError: (e) {
          final errText = e.toString().replaceFirst('Exception: ', '');
          _finishTurn(currentAnswer.isNotEmpty ? currentAnswer : '⚠️ $errText');
        },
        onDone: () {
          _finishTurn(currentAnswer);
        },
        cancelOnError: true,
      );
    } catch (e) {
      _finishTurn('⚠️ ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  void _stopStreaming() {
    _streamSubscription?.cancel();
    _streamSubscription = null;
    _activeApiService?.dispose();
    _activeApiService = null;
    if (_streamBuffer.isNotEmpty) {
      _finishTurn(_streamBuffer);
    } else {
      setState(() => _isStreaming = false);
    }
  }

  void _finishTurn(String text) {
    _streamSubscription?.cancel();
    _streamSubscription = null;
    _activeApiService?.dispose();
    _activeApiService = null;

    final cleaned = stripReasoning(text).trim();
    if (cleaned.isNotEmpty) {
      _messages.add(ChatMessage(role: 'assistant', content: cleaned));
      widget.settingsService.saveHistory(_messages);
    }

    if (mounted) {
      setState(() {
        _isStreaming = false;
        _streamBuffer = '';
      });
      _scrollToBottom();
    }
  }

  Future<void> _startNewChat() async {
    _stopStreaming();
    setState(() {
      _messages.clear();
      _streamBuffer = '';
    });
    await widget.settingsService.clearHistory();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Started a new conversation.')),
      );
    }
  }

  @override
  void dispose() {
    _streamSubscription?.cancel();
    _activeApiService?.dispose();
    _inputCtl.dispose();
    _scrollCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Status dot indicator
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _isStreaming ? HudTheme.orange : HudTheme.good,
                boxShadow: [
                  BoxShadow(
                    color: _isStreaming ? HudTheme.orangeGlow : HudTheme.good.withValues(alpha: 0.5),
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
            const Text('J.A.R.V.I.S.'),
            const SizedBox(width: 8),
            // Orb placeholder circle
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: HudTheme.cyan, width: 1.2),
                color: HudTheme.cyanDim,
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: HudTheme.cyan),
            color: HudTheme.bgRaised,
            onSelected: (val) {
              if (val == 'new') {
                _startNewChat();
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'new',
                child: Row(
                  children: [
                    Icon(Icons.refresh, color: HudTheme.cyan, size: 18),
                    SizedBox(width: 8),
                    Text('New Chat', style: TextStyle(color: HudTheme.textPrimary)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Message feed
          Expanded(
            child: _messages.isEmpty && _streamBuffer.isEmpty
                ? _buildEmptyState()
                : ListView.builder(
                    controller: _scrollCtl,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    itemCount: _messages.length + (_isStreaming ? 1 : 0),
                    itemBuilder: (ctx, i) {
                      if (i < _messages.length) {
                        return _buildBubble(_messages[i]);
                      }
                      // Streaming active reply
                      return _buildStreamingBubble(_streamBuffer);
                    },
                  ),
          ),

          // Bottom Input Bar & reserved mic slot
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: HudTheme.cyan, width: 1.5),
              color: HudTheme.cyanDim,
              boxShadow: const [
                BoxShadow(color: HudTheme.cyanGlow, blurRadius: 16),
              ],
            ),
            child: const Icon(Icons.bolt, color: HudTheme.cyan, size: 28),
          ),
          const SizedBox(height: 16),
          const Text(
            'J.A.R.V.I.S. READY',
            style: TextStyle(
              color: HudTheme.cyan,
              letterSpacing: 2,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'At your service, Sir.',
            style: TextStyle(color: HudTheme.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildBubble(ChatMessage msg) {
    final isUser = msg.role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        decoration: BoxDecoration(
          color: isUser ? HudTheme.bgRaised : HudTheme.bg2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isUser ? HudTheme.borderSubtle : HudTheme.borderActive,
            width: 1,
          ),
          boxShadow: isUser
              ? null
              : const [
                  BoxShadow(
                    color: HudTheme.cyanDim,
                    blurRadius: 10,
                    spreadRadius: -2,
                  ),
                ],
        ),
        child: SelectableText(
          msg.content,
          style: const TextStyle(
            color: HudTheme.textPrimary,
            fontSize: 14,
            height: 1.4,
          ),
        ),
      ),
    );
  }

  Widget _buildStreamingBubble(String buffer) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        decoration: BoxDecoration(
          color: HudTheme.bg2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: HudTheme.cyan, width: 1),
          boxShadow: const [
            BoxShadow(
              color: HudTheme.cyanGlow,
              blurRadius: 12,
              spreadRadius: -1,
            ),
          ],
        ),
        child: buffer.isEmpty
            ? const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.5, color: HudTheme.cyan),
                  ),
                  SizedBox(width: 8),
                  Text('Thinking...', style: TextStyle(color: HudTheme.cyan, fontSize: 13)),
                ],
              )
            : SelectableText(
                buffer,
                style: const TextStyle(
                  color: HudTheme.textPrimary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: const BoxDecoration(
        color: HudTheme.bg1,
        border: Border(
          top: BorderSide(color: HudTheme.borderSubtle, width: 0.8),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            // Message input field
            Expanded(
              child: TextField(
                controller: _inputCtl,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
                style: const TextStyle(color: HudTheme.textPrimary, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'Ask J.A.R.V.I.S....',
                  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // Reserved empty mic slot for hold-to-talk (NOT built yet)
            Tooltip(
              message: 'Hold-to-talk mic reserved',
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: HudTheme.bgRaised,
                  border: Border.all(color: HudTheme.borderSubtle, width: 1),
                ),
                child: const Icon(
                  Icons.mic_none,
                  color: HudTheme.textMuted,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 8),

            // Send / Stop button
            if (_isStreaming)
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: HudTheme.orangeDim,
                  side: const BorderSide(color: HudTheme.orange, width: 1),
                ),
                icon: const Icon(Icons.stop, color: HudTheme.orange, size: 20),
                onPressed: _stopStreaming,
                tooltip: 'Stop response',
              )
            else
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: HudTheme.cyanDim,
                  side: const BorderSide(color: HudTheme.cyan, width: 1),
                ),
                icon: const Icon(Icons.arrow_upward, color: HudTheme.cyan, size: 20),
                onPressed: _sendMessage,
                tooltip: 'Send message',
              ),
          ],
        ),
      ),
    );
  }
}
