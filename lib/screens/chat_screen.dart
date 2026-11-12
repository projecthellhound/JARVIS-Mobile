import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../nvidia_defaults.dart';
import '../services/nvidia_api_service.dart';
import '../services/settings_service.dart';
import '../services/voice_service.dart';
import '../theme/hud_theme.dart';
import '../widgets/orbital_core_visual.dart';

class ChatScreen extends StatefulWidget {
  final SettingsService settingsService;
  final VoiceService? voiceService;

  const ChatScreen({
    super.key,
    required this.settingsService,
    this.voiceService,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with SingleTickerProviderStateMixin {
  final List<ChatMessage> _messages = [];
  final _inputCtl = TextEditingController();
  final _scrollCtl = ScrollController();

  late final VoiceService _voiceService;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  bool _isStreaming = false;
  String _streamBuffer = '';
  StreamSubscription<StreamToken>? _streamSubscription;
  NvidiaApiService? _activeApiService;
  StreamController<String>? _ttsStreamController;

  // Voice-first UI state
  bool _voiceMode = true;
  bool _speakerMuted = false;
  bool _isHoldingMic = false;
  bool _isSlidingToCancel = false;
  Offset _dragStartPos = Offset.zero;
  String _partialSpeechText = '';
  String _activeModel = '';

  @override
  void initState() {
    super.initState();
    _voiceService = widget.voiceService ?? VoiceService(settingsService: widget.settingsService);
    _voiceService.onNotice = (notice) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(notice),
          backgroundColor: HudTheme.bgRaised,
          duration: const Duration(seconds: 3),
        ),
      );
    };

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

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
    if (text.isEmpty) return;
    _inputCtl.clear();
    await _sendUserQuery(text, isVoice: false);
  }

  Future<void> _sendUserQuery(String text, {bool isVoice = false}) async {
    if (text.isEmpty || _isStreaming) return;

    final apiKey = await widget.settingsService.getApiKey();
    if (apiKey.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your NVIDIA API key in Settings first.')),
      );
      return;
    }

    // Barge-in: interrupt any previous speech
    await _voiceService.stopPlayback();

    final baseUrl = await widget.settingsService.getBaseUrl();
    final routingMode = await widget.settingsService.getRoutingMode();
    final fastModel = await widget.settingsService.getFastModel();
    final deepModel = await widget.settingsService.getDeepModel();
    final configuredModel = await widget.settingsService.getModel();

    String effectiveModel;
    if (routingMode == 'auto') {
      effectiveModel = selectModelForTask(
        text,
        routingMode: 'auto',
        isVoice: isVoice,
        customFastModel: fastModel,
        customDeepModel: deepModel,
      );
    } else if (routingMode == 'fast') {
      effectiveModel = fastModel;
    } else if (routingMode == 'deep') {
      effectiveModel = deepModel;
    } else {
      effectiveModel = configuredModel;
    }

    final userMsg = ChatMessage(role: 'user', content: text);
    setState(() {
      _messages.add(userMsg);
      _isStreaming = true;
      _streamBuffer = '';
      _activeModel = effectiveModel;
    });
    _scrollToBottom();

    final temp = await widget.settingsService.getTemperature();
    final topP = await widget.settingsService.getTopP();
    final maxTokens = await widget.settingsService.getMaxTokens();
    final extraFields = await widget.settingsService.getExtraFields();
    final systemPrompt = await widget.settingsService.getSystemPrompt();
    final maxTurns = await widget.settingsService.getMaxTurns();

    _activeApiService = NvidiaApiService();
    var currentAnswer = '';
    var inReasoning = false;

    // Set up TTS streaming pipeline
    _ttsStreamController = StreamController<String>();
    if (!_speakerMuted) {
      _voiceService.speakChunks(_ttsStreamController!.stream);
    }

    try {
      final stream = _activeApiService!.streamChat(
        apiKey: apiKey,
        messages: _messages,
        baseUrl: baseUrl,
        model: effectiveModel,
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
            return;
          }

          final delta = token.text;
          if (delta.contains('<think>') || delta.contains('<thinking>') || delta.contains('<reasoning>')) {
            inReasoning = true;
          }

          if (!inReasoning) {
            currentAnswer += delta;
            if (!_speakerMuted && _ttsStreamController != null && !_ttsStreamController!.isClosed) {
              _ttsStreamController!.add(delta);
            }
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
          if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
            _ttsStreamController!.close();
          }
          final errText = e.toString().replaceFirst('Exception: ', '');
          _finishTurn(currentAnswer.isNotEmpty ? currentAnswer : '⚠️ $errText');
        },
        onDone: () {
          if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
            _ttsStreamController!.close();
          }
          _finishTurn(currentAnswer);
        },
        cancelOnError: true,
      );
    } catch (e) {
      if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
        _ttsStreamController!.close();
      }
      _finishTurn('⚠️ ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  void _stopStreaming() {
    _streamSubscription?.cancel();
    _streamSubscription = null;
    _activeApiService?.dispose();
    _activeApiService = null;
    if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
      _ttsStreamController!.close();
    }
    _voiceService.stopPlayback();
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

  // ── Hold-to-Talk Gesture Handlers ──────────────────────────

  Future<void> _handlePointerDown(PointerDownEvent event) async {
    // If speaking or streaming, tapping the mic acts as barge-in
    if (_voiceService.state == VoiceState.speaking || _isStreaming) {
      HapticFeedback.mediumImpact();
      _stopStreaming();
      return;
    }

    _dragStartPos = event.position;
    setState(() {
      _isHoldingMic = true;
      _isSlidingToCancel = false;
      _partialSpeechText = '';
    });
    HapticFeedback.mediumImpact();

    await _voiceService.startListening(
      onPartial: (transcript) {
        if (mounted) {
          setState(() {
            _partialSpeechText = transcript;
          });
        }
      },
    );
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_isHoldingMic) return;
    final dy = event.position.dy - _dragStartPos.dy;
    final dx = (event.position.dx - _dragStartPos.dx).abs();

    if (dy < -50 || dx > 60) {
      if (!_isSlidingToCancel) {
        HapticFeedback.selectionClick();
        setState(() => _isSlidingToCancel = true);
      }
    } else {
      if (_isSlidingToCancel) {
        setState(() => _isSlidingToCancel = false);
      }
    }
  }

  Future<void> _handlePointerUp(PointerUpEvent event) async {
    if (!_isHoldingMic) return;

    if (_isSlidingToCancel) {
      HapticFeedback.lightImpact();
      await _voiceService.cancelListening();
      if (mounted) {
        setState(() {
          _isHoldingMic = false;
          _isSlidingToCancel = false;
          _partialSpeechText = '';
        });
      }
    } else {
      HapticFeedback.lightImpact();
      final transcript = await _voiceService.stopListening();
      if (mounted) {
        setState(() {
          _isHoldingMic = false;
          _isSlidingToCancel = false;
          _partialSpeechText = '';
        });
      }
      if (transcript.trim().isNotEmpty) {
        await _sendUserQuery(transcript.trim(), isVoice: true);
      }
    }
  }

  Future<void> _handlePointerCancel(PointerCancelEvent event) async {
    if (!_isHoldingMic) return;
    await _voiceService.cancelListening();
    if (mounted) {
      setState(() {
        _isHoldingMic = false;
        _isSlidingToCancel = false;
        _partialSpeechText = '';
      });
    }
  }

  @override
  void dispose() {
    _streamSubscription?.cancel();
    _activeApiService?.dispose();
    _ttsStreamController?.close();
    _pulseController.dispose();
    _inputCtl.dispose();
    _scrollCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VoiceState>(
      valueListenable: _voiceService.stateNotifier,
      builder: (context, voiceState, _) {
        return Scaffold(
          appBar: _buildAppBar(voiceState),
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
                          return _buildStreamingBubble(_streamBuffer);
                        },
                      ),
              ),

              // Bottom control area (voice-first or keyboard)
              _voiceMode
                  ? _buildVoiceControlArea(voiceState)
                  : _buildKeyboardInputBar(),
            ],
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(VoiceState voiceState) {
    Color indicatorColor = HudTheme.good;
    Color glowColor = HudTheme.good.withValues(alpha: 0.5);

    if (_isHoldingMic || voiceState == VoiceState.listening) {
      indicatorColor = HudTheme.cyan;
      glowColor = HudTheme.cyanGlow;
    } else if (_isStreaming || voiceState == VoiceState.thinking) {
      indicatorColor = HudTheme.orange;
      glowColor = HudTheme.orangeGlow;
    } else if (voiceState == VoiceState.speaking) {
      indicatorColor = HudTheme.cyan;
      glowColor = HudTheme.cyanGlow;
    }

    return AppBar(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: indicatorColor,
              boxShadow: [
                BoxShadow(
                  color: glowColor,
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const Text('J.A.R.V.I.S.'),
          const SizedBox(width: 8),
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
        // Speaker mute toggle
        IconButton(
          icon: Icon(
            _speakerMuted ? Icons.volume_off : Icons.volume_up,
            color: _speakerMuted ? HudTheme.textMuted : HudTheme.cyan,
            size: 20,
          ),
          tooltip: _speakerMuted ? 'Unmute voice replies' : 'Mute voice replies',
          onPressed: () {
            setState(() => _speakerMuted = !_speakerMuted);
            if (_speakerMuted) {
              _voiceService.stopPlayback();
            }
          },
        ),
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
    );
  }

  Widget _buildEmptyState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          JarvisOrbitalCoreWidget(
            size: 140,
          ),
          SizedBox(height: 16),
          Text(
            'J.A.R.V.I.S. READY',
            style: TextStyle(
              color: HudTheme.cyan,
              letterSpacing: 2,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          SizedBox(height: 6),
          Text(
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
    final isFastTier = _activeModel == kDefaultFastModel ||
        _activeModel == kDefaultLagunaModel ||
        _activeModel.contains('bolt') ||
        _activeModel.contains('laguna');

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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_activeModel.isNotEmpty) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isFastTier
                      ? HudTheme.cyan.withValues(alpha: 0.15)
                      : HudTheme.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: isFastTier ? HudTheme.cyan : HudTheme.orange,
                    width: 0.6,
                  ),
                ),
                child: Text(
                  isFastTier ? '⚡ FAST ROUTE' : '🧠 DEEP ROUTE',
                  style: TextStyle(
                    color: isFastTier ? HudTheme.cyan : HudTheme.orange,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
            buffer.isEmpty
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
          ],
        ),
      ),
    );
  }

  // ── Voice Control Bottom Area (Voice-First UI) ─────────────

  Widget _buildVoiceControlArea(VoiceState voiceState) {
    String statusText = 'HOLD TO TALK';
    Color statusColor = HudTheme.textMuted;

    if (_isHoldingMic) {
      if (_isSlidingToCancel) {
        statusText = 'RELEASE TO CANCEL';
        statusColor = HudTheme.danger;
      } else {
        statusText = _partialSpeechText.isNotEmpty
            ? '"$_partialSpeechText"'
            : 'LISTENING... (Slide up to cancel)';
        statusColor = HudTheme.cyan;
      }
    } else if (_isStreaming || voiceState == VoiceState.thinking) {
      statusText = 'THINKING...';
      statusColor = HudTheme.orange;
    } else if (voiceState == VoiceState.speaking) {
      statusText = 'SPEAKING... (Tap to interrupt)';
      statusColor = HudTheme.cyan;
    }

    final isBusy = _isStreaming || voiceState == VoiceState.speaking;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
        color: HudTheme.bg1,
        border: Border(
          top: BorderSide(color: HudTheme.borderSubtle, width: 0.8),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Status label
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                statusText,
                key: ValueKey(statusText),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Controls row: Keyboard toggle, Big central Mic button, Stop/Cancel button
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // Keyboard mode toggle
                IconButton(
                  icon: const Icon(Icons.keyboard, color: HudTheme.cyan, size: 24),
                  tooltip: 'Switch to keyboard',
                  onPressed: () => setState(() => _voiceMode = false),
                ),

                // Big central glowing mic button with hold-to-talk pointer gestures
                Listener(
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerUp,
                  onPointerCancel: _handlePointerCancel,
                  child: ScaleTransition(
                    scale: _isHoldingMic ? _pulseAnimation : const AlwaysStoppedAnimation(1.0),
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isSlidingToCancel
                            ? HudTheme.danger.withValues(alpha: 0.2)
                            : (_isHoldingMic ? HudTheme.cyanDim : HudTheme.bgRaised),
                        border: Border.all(
                          color: _isSlidingToCancel
                              ? HudTheme.danger
                              : (_isHoldingMic ? HudTheme.cyan : HudTheme.borderActive),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: _isSlidingToCancel
                                ? HudTheme.danger.withValues(alpha: 0.4)
                                : (_isHoldingMic ? HudTheme.cyanGlow : Colors.transparent),
                            blurRadius: 18,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Icon(
                        isBusy ? Icons.stop : Icons.mic,
                        color: _isSlidingToCancel
                            ? HudTheme.danger
                            : (isBusy ? HudTheme.orange : HudTheme.cyan),
                        size: 32,
                      ),
                    ),
                  ),
                ),

                // Stop button (visible when speaking or thinking) or spacer
                if (isBusy)
                  IconButton(
                    icon: const Icon(Icons.stop_circle, color: HudTheme.orange, size: 28),
                    tooltip: 'Stop response',
                    onPressed: _stopStreaming,
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Keyboard Input Bar (Text Mode) ─────────────────────────

  Widget _buildKeyboardInputBar() {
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
            // Switch back to Voice mode
            IconButton(
              icon: const Icon(Icons.mic, color: HudTheme.cyan, size: 22),
              tooltip: 'Switch to voice mode',
              onPressed: () => setState(() => _voiceMode = true),
            ),
            const SizedBox(width: 4),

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
