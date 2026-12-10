import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../nvidia_defaults.dart';
import '../services/nvidia_api_service.dart';
import '../services/settings_service.dart';
import '../services/voice_service.dart';
import '../theme/hud_theme.dart';
import 'settings_screen.dart';
import '../widgets/jarvis_core_shader.dart';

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

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final List<ChatMessage> _messages = [];
  final _inputCtl = TextEditingController();
  final _scrollCtl = ScrollController();

  late final VoiceService _voiceService;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  /// How far the transcript has been pulled into view: 0 is voice-only with
  /// the core centred, 1 is the conversation with the core parked.
  ///
  /// Driven by dragging the core, never by a message arriving. Speaking to
  /// J.A.R.V.I.S. should not shove a wall of text in front of you.
  late final AnimationController _reveal;

  bool _isStreaming = false;
  String _streamBuffer = '';
  StreamSubscription<StreamToken>? _streamSubscription;
  NvidiaApiService? _activeApiService;
  StreamController<String>? _ttsStreamController;

  /// Identifies the live conversation turn.
  ///
  /// Incremented whenever a turn starts or is abandoned. Every asynchronous
  /// continuation captures the value it began with and compares before acting,
  /// which is what stops a cancelled request's late response from writing into
  /// a newer turn. Cheaper and harder to get wrong than trying to guarantee
  /// every in-flight future is actually dead.
  int _turnId = 0;

  // Voice-first UI state
  bool _voiceMode = true;
  bool _speakerMuted = false;
  bool _isHoldingMic = false;
  bool _isSlidingToCancel = false;
  bool _forceDeepNextMessage = false;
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

    _reveal = AnimationController(vsync: this, value: 0);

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

    // Barge-in: retire whatever turn was running, then interrupt its speech.
    _turnId++;
    await _voiceService.stopPlayback();

    final baseUrl = await widget.settingsService.getBaseUrl();
    final routingMode = await widget.settingsService.getRoutingMode();
    final fastModel = await widget.settingsService.getFastModel();
    final deepModel = await widget.settingsService.getDeepModel();
    final configuredModel = await widget.settingsService.getModel();

    final forcedDeep = _forceDeepNextMessage;
    if (_forceDeepNextMessage) {
      setState(() => _forceDeepNextMessage = false);
    }

    String effectiveModel;
    if (routingMode == 'auto') {
      effectiveModel = selectModel(
        routingMode: 'auto',
        forceDeep: forcedDeep,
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

    final isDeepTier = (effectiveModel == deepModel) ||
        (!effectiveModel.contains('bolt') && !effectiveModel.contains('laguna') && (effectiveModel.contains('550b') || forcedDeep));
    final primaryTier = isDeepTier ? 'deep' : 'fast';
    final alternateModel = (primaryTier == 'deep') ? fastModel : deepModel;
    final alternateTier = (primaryTier == 'deep') ? 'fast' : 'deep';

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

    // Set up TTS streaming pipeline
    _ttsStreamController = StreamController<String>();
    if (!_speakerMuted) {
      _voiceService.speakChunks(_ttsStreamController!.stream);
    }

    Future<void> executeStream({
      required String modelToUse,
      required String tierToUse,
      required bool isRetryTier,
      required bool skipExtraFields,
    }) async {
      final turn = _turnId;
      final modelsRejectingExtra = await widget.settingsService.getModelsRejectingExtraFields();
      final effectiveExtra = (skipExtraFields || modelsRejectingExtra.contains(modelToUse)) ? '' : extraFields;
      final initialTimeout = (tierToUse == 'deep') ? kDeepTimeout : kFastTimeout;

      _activeApiService = NvidiaApiService();
      var currentAnswer = '';
      var inReasoning = false;
      var firstTokenReceived = false;
      Timer? initialTokenTimer;

      void cleanupTimer() {
        initialTokenTimer?.cancel();
        initialTokenTimer = null;
      }

      void handleFailure(dynamic error, {bool isTimeout = false}) async {
        // A failure from a retired turn must not surface an error banner or
        // trigger a tier fallback inside whatever is running now.
        if (turn != _turnId) return;
        cleanupTimer();
        _streamSubscription?.cancel();
        _streamSubscription = null;
        _activeApiService?.dispose();
        _activeApiService = null;

        final errStr = error.toString();

        // 1. If extra fields rejected (400 or 422) and not already skipped, mark & retry same model without extra
        if (!firstTokenReceived && !skipExtraFields && effectiveExtra.isNotEmpty &&
            (errStr.contains('400') || errStr.contains('422'))) {
          await widget.settingsService.markModelRejectsExtraFields(modelToUse);
          return executeStream(
            modelToUse: modelToUse,
            tierToUse: tierToUse,
            isRetryTier: isRetryTier,
            skipExtraFields: true,
          );
        }

        // 2. Automatic Fallback to alternate tier if failed before first token (never loop)
        final isEligibleError = isTimeout ||
            errStr.contains('404') ||
            errStr.contains('410') ||
            errStr.contains('429') ||
            errStr.contains('500') ||
            errStr.contains('502') ||
            errStr.contains('503') ||
            errStr.contains('504') ||
            errStr.contains('retired or not available') ||
            errStr.contains('timed out') ||
            errStr.contains('Connection') ||
            errStr.contains('Network connection');

        if (!firstTokenReceived && !isRetryTier && isEligibleError) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Primary $tierToUse route failed. Retrying with $alternateTier route...'),
                backgroundColor: HudTheme.bgRaised,
                duration: const Duration(seconds: 3),
              ),
            );
            setState(() {
              _activeModel = alternateModel;
            });
          }
          return executeStream(
            modelToUse: alternateModel,
            tierToUse: alternateTier,
            isRetryTier: true,
            skipExtraFields: false,
          );
        }

        // 3. Otherwise terminal failure
        if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
          _ttsStreamController!.close();
        }
        final cleanedErr = errStr.replaceFirst('Exception: ', '');
        _finishTurn(currentAnswer.isNotEmpty ? currentAnswer : '⚠️ $cleanedErr', tier: tierToUse);
      }

      initialTokenTimer = Timer(initialTimeout, () {
        if (!firstTokenReceived) {
          handleFailure(
            Exception('Initial token response timed out after ${initialTimeout.inSeconds} seconds.'),
            isTimeout: true,
          );
        }
      });

      try {
        final stream = _activeApiService!.streamChat(
          apiKey: apiKey,
          messages: _messages,
          baseUrl: baseUrl,
          model: modelToUse,
          temperature: temp,
          topP: topP,
          maxTokens: maxTokens,
          extraFieldsJson: effectiveExtra,
          systemPrompt: systemPrompt,
          maxTurns: maxTurns,
        );

        _streamSubscription = stream.listen(
          (token) {
            // Belongs to a turn the operator has since abandoned.
            if (turn != _turnId) return;

            if (!firstTokenReceived) {
              firstTokenReceived = true;
              cleanupTimer();
            }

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
            handleFailure(e);
          },
          onDone: () {
            cleanupTimer();
            // The turn was interrupted; _stopStreaming has already recorded
            // what was actually delivered. Completing again would append a
            // duplicate and relabel a cut-off answer as finished.
            if (turn != _turnId) return;
            if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
              _ttsStreamController!.close();
            }
            _finishTurn(currentAnswer, tier: tierToUse);
          },
          cancelOnError: true,
        );
      } catch (e) {
        handleFailure(e);
      }
    }

    await executeStream(
      modelToUse: effectiveModel,
      tierToUse: primaryTier,
      isRetryTier: false,
      skipExtraFields: false,
    );
  }

  void _stopStreaming() {
    // Retire the turn first. Anything still in flight — a streamed token, a
    // synthesis response already on the wire — checks this id before it is
    // allowed to touch the transcript or the speakers, so a late arrival
    // cannot resurrect a turn the operator has already killed.
    _turnId++;
    _streamSubscription?.cancel();
    _streamSubscription = null;
    _activeApiService?.dispose();
    _activeApiService = null;
    if (_ttsStreamController != null && !_ttsStreamController!.isClosed) {
      _ttsStreamController!.close();
    }
    _voiceService.stopPlayback();
    if (_streamBuffer.isNotEmpty) {
      final isDeep = _activeModel.contains('550b') || _activeModel.contains('deep');
      _finishTurn(_streamBuffer, tier: isDeep ? 'deep' : 'fast', interrupted: true);
    } else {
      setState(() => _isStreaming = false);
    }
  }

  void _finishTurn(String text, {String? tier, bool interrupted = false}) {
    _streamSubscription?.cancel();
    _streamSubscription = null;
    _activeApiService?.dispose();
    _activeApiService = null;

    final cleaned = stripReasoning(text).trim();
    if (cleaned.isNotEmpty) {
      _messages.add(ChatMessage(
        role: 'assistant',
        content: cleaned,
        modelTier: tier,
        interrupted: interrupted,
      ));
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
    _reveal.dispose();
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
          appBar: _buildAppBar(),
          body: Column(
            children: [
              // Conversation region. The core lives in here rather than above
              // the whole screen, so it can travel without ever colliding with
              // the controls below.
              Expanded(child: _buildConversationArea()),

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

  PreferredSizeWidget _buildAppBar() {
    // The core already says what state J.A.R.V.I.S. is in; a status dot beside
    // the title only repeats it less well.
    return AppBar(
      title: const Text('J.A.R.V.I.S.'),
      actions: [
        IconButton(
          icon: Icon(
            _speakerMuted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
            color: _speakerMuted ? HudTheme.textMuted : HudTheme.textSecondary,
          ),
          tooltip: _speakerMuted ? 'Unmute' : 'Mute',
          onPressed: () {
            setState(() => _speakerMuted = !_speakerMuted);
            if (_speakerMuted) _voiceService.stopPlayback();
          },
        ),
        IconButton(
          icon: const Icon(Icons.refresh, color: HudTheme.textSecondary),
          tooltip: 'New conversation',
          onPressed: _startNewChat,
        ),
        IconButton(
          icon: const Icon(Icons.settings_outlined, color: HudTheme.textSecondary),
          tooltip: 'Settings',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SettingsScreen(settingsService: widget.settingsService),
            ),
          ),
        ),
      ],
    );
  }

  /// Map the app's flags onto the desktop core's state machine.
  CoreState get _coreState {
    final voiceState = _voiceService.state;
    if (_isHoldingMic || voiceState == VoiceState.listening) {
      return CoreState.listening;
    }
    if (_isStreaming || voiceState == VoiceState.thinking) {
      return CoreState.thinking;
    }
    if (voiceState == VoiceState.speaking) return CoreState.speaking;
    return CoreState.idle;
  }

  /// Size of the core when it owns the screen, and when it is parked.
  static const double _coreLarge = 200;
  static const double _coreSmall = 68;

  /// The conversation, with the core travelling across it.
  ///
  /// The core is built exactly once and merely repositioned. Rendering it in
  /// two places and swapping visibility would discard the shader's state on
  /// every transition — the plasma would jump rather than carry on churning —
  /// and would briefly run two copies of a per-pixel shader at once.
  Widget _buildConversationArea() {
    return LayoutBuilder(
      builder: (context, box) {
        return AnimatedBuilder(
          animation: _reveal,
          builder: (context, _) {
            final t = Curves.easeInOutCubic.transform(_reveal.value);
            final size = _coreLarge + (_coreSmall - _coreLarge) * t;

            // Centred and commanding at rest; parked bottom-left once the
            // operator has asked to see what was said.
            final restLeft = (box.maxWidth - size) / 2;
            final restTop = (box.maxHeight - size) / 2 - 36;
            const parkedLeft = 12.0;
            final parkedTop = box.maxHeight - size - 8;

            return Stack(
              children: [
                // The transcript fades up as the core is drawn down. It is
                // never forced on the operator: a voice conversation stays a
                // voice conversation until they ask to read it.
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: t < 0.5,
                    child: Opacity(
                      opacity: t,
                      child: _messages.isEmpty && _streamBuffer.isEmpty
                          ? const SizedBox.expand()
                          : ListView.builder(
                              controller: _scrollCtl,
                              padding: const EdgeInsets.only(
                                left: 14,
                                right: 14,
                                top: 12,
                                // Keep the last message clear of the core.
                                bottom: _coreSmall + 16,
                              ),
                              itemCount:
                                  _messages.length + (_isStreaming ? 1 : 0),
                              itemBuilder: (ctx, i) {
                                if (i < _messages.length) {
                                  return _buildBubble(_messages[i]);
                                }
                                return _buildStreamingBubble(_streamBuffer);
                              },
                            ),
                    ),
                  ),
                ),

                // Greeting and the hint that the transcript is down there.
                Positioned(
                  left: 0,
                  right: 0,
                  top: restTop + _coreLarge + 10,
                  child: Opacity(
                    opacity: (1 - t * 2).clamp(0.0, 1.0),
                    child: IgnorePointer(
                      child: Column(
                        children: [
                          const Text(
                            'At your service, Sir.',
                            style: TextStyle(
                                color: HudTheme.textSecondary, fontSize: 13),
                          ),
                          const SizedBox(height: 18),
                          if (_messages.isNotEmpty)
                            Column(
                              children: [
                                Icon(Icons.keyboard_arrow_down,
                                    size: 18,
                                    color: HudTheme.textMuted
                                        .withValues(alpha: 0.7)),
                                const Text(
                                  'Pull down for the transcript',
                                  style: TextStyle(
                                      color: HudTheme.textMuted, fontSize: 11),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                Positioned(
                  left: restLeft + (parkedLeft - restLeft) * t,
                  top: restTop + (parkedTop - restTop) * t,
                  width: size,
                  height: size,
                  // Dragging the core itself is what moves it, so this is the
                  // one thing on screen that must stay hit-testable.
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (d) {
                      if (_messages.isEmpty && _streamBuffer.isEmpty) return;
                      final span = box.maxHeight * 0.45;
                      _reveal.value =
                          (_reveal.value + d.delta.dy / span).clamp(0.0, 1.0);
                    },
                    onVerticalDragEnd: (d) {
                      // Settle whichever way the gesture was already going;
                      // a flick should not need to cross the halfway mark.
                      final v = d.primaryVelocity ?? 0;
                      final open = v.abs() > 250 ? v > 0 : _reveal.value > 0.5;
                      _settleReveal(open);
                    },
                    onTap: () {
                      if (_reveal.value > 0.5) _settleReveal(false);
                    },
                    child: JarvisCoreShader(
                      // Stable identity across the move, so the widget is
                      // carried rather than rebuilt.
                      key: const ValueKey('jarvis-core'),
                      size: size,
                      state: _coreState,
                      audioEnergy: _voiceService.state == VoiceState.speaking
                          ? 0.6
                          : 0.0,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Animate the transcript open or closed.
  void _settleReveal(bool open) {
    _reveal.animateTo(
      open ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isUser && msg.modelTier != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: msg.modelTier == 'deep'
                      ? HudTheme.orange.withValues(alpha: 0.15)
                      : HudTheme.cyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: msg.modelTier == 'deep' ? HudTheme.orange : HudTheme.cyan,
                    width: 0.6,
                  ),
                ),
                child: Text(
                  msg.modelTier == 'deep' ? '🧠 DEEP' : '⚡ FAST',
                  style: TextStyle(
                    color: msg.modelTier == 'deep' ? HudTheme.orange : HudTheme.cyan,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
            SelectableText(
              msg.content,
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
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                statusText,
                key: ValueKey(statusText),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: statusColor, fontSize: 12),
              ),
            ),
            const SizedBox(height: 18),

            // Centre belongs to the hold control alone. The two mode toggles
            // sit small and quiet at the edges; a single stop lives on the
            // right, and only while there is something to stop.
            Row(
              children: [
                _edgeButton(
                  icon: Icons.keyboard_outlined,
                  tooltip: 'Type instead',
                  active: false,
                  onPressed: () {
                // Choosing to type is an explicit request to read along.
                setState(() => _voiceMode = false);
                _settleReveal(true);
              },
                ),
                const SizedBox(width: 4),
                _edgeButton(
                  icon: Icons.psychology_outlined,
                  tooltip: _forceDeepNextMessage
                      ? 'Deep reasoning on for the next turn'
                      : 'Use deep reasoning for the next turn',
                  active: _forceDeepNextMessage,
                  onPressed: () => setState(
                    () => _forceDeepNextMessage = !_forceDeepNextMessage,
                  ),
                ),
                Expanded(child: Center(child: _buildHoldControl(isBusy))),
                SizedBox(
                  width: 72,
                  child: isBusy
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: _edgeButton(
                            icon: Icons.stop_outlined,
                            tooltip: 'Stop',
                            active: true,
                            onPressed: _stopStreaming,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Small, quiet control for the edges of the hold row.
  Widget _edgeButton({
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      iconSize: 19,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      icon: Icon(icon, color: active ? HudTheme.cyan : HudTheme.textMuted),
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }

  /// Hold-to-talk. A fingerprint rather than a microphone: it reads as a
  /// place to rest your thumb, which is what it is.
  Widget _buildHoldControl(bool isBusy) {
    final cancelling = _isSlidingToCancel;
    final holding = _isHoldingMic;

    final ring = cancelling
        ? HudTheme.danger
        : (holding ? HudTheme.cyan : HudTheme.borderActive);

    return Listener(
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: ScaleTransition(
        scale: holding ? _pulseAnimation : const AlwaysStoppedAnimation(1.0),
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: cancelling
                ? HudTheme.danger.withValues(alpha: 0.12)
                : (holding ? HudTheme.cyanDim : Colors.transparent),
            border: Border.all(color: ring, width: 1.2),
          ),
          child: Icon(
            Icons.fingerprint,
            size: 34,
            color: cancelling ? HudTheme.danger : (holding ? HudTheme.cyan : HudTheme.textSecondary),
          ),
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

            // Force Deep toggle button
            IconButton(
              icon: Icon(
                Icons.psychology,
                color: _forceDeepNextMessage ? HudTheme.orange : HudTheme.textMuted,
                size: 22,
              ),
              tooltip: _forceDeepNextMessage ? 'Deep route forced' : 'Force Deep route for next turn',
              onPressed: () {
                setState(() => _forceDeepNextMessage = !_forceDeepNextMessage);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(_forceDeepNextMessage
                        ? 'Deep route forced for next message'
                        : 'Auto routing restored'),
                    duration: const Duration(seconds: 1),
                  ),
                );
              },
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
