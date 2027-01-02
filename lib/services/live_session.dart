import 'dart:async';

/// Foreground-only turn detection. Android supplies partial and final words.
/// Each recognition cycle can deliver at most one utterance.
class LiveSession {
  LiveSession(
      {required this.listen,
      required this.cancel,
      required this.foreground,
      required this.playback,
      required this.partial,
      required this.submit,
      required this.ended,
      this.isListening,
      this.onProbe});
  final Future<void> Function(void Function(String, bool)) listen;
  final Future<void> Function() cancel;
  final bool Function() foreground;
  final String Function() playback;
  final void Function(String) partial;
  final Future<void> Function(String) submit;
  final void Function(String?) ended;

  final void Function(bool)? onProbe;
  final bool Function()? isListening;
  Timer? _expiry, _watchdog, _startup, _settle;
  bool _confirmed = false, _closing = false, _settled = false;
  int _peaks = 0;
  double _floor = 3;
  bool _probing = false;
  DateTime? _lastProbe;

  // Android RMS is route-dependent and contains speaker leakage. A sustained
  // onset is only supporting evidence for a spoken stop. Never pause,
  // attenuate or cancel playback solely because of microphone energy.
  void level(double rms) {
    if (!_open || !_accepting || _text.isNotEmpty || !rms.isFinite) {
      return;
    }
    if (!foreground()) {
      stop();
      return;
    }
    final now = DateTime.now();
    if (playback().isEmpty) {
      _peaks = 0;
      _floor = .9 * _floor + .1 * rms.clamp(0, 6);
      return;
    }
    final strong = rms >= (_floor + 3.5).clamp(5.5, 9.5);
    if (_probing) {
      // Require a second observation beyond the initial transient.
      if (strong && !_confirmed && _settled) {
        _confirmed = true;
        _expiry?.cancel();
        _expiry = Timer(const Duration(milliseconds: 1250), _clearProbe);
      }
      return;
    }
    if (_lastProbe != null &&
        now.difference(_lastProbe!).inMilliseconds < 1050) {
      return;
    }
    _peaks = strong ? _peaks + 1 : 0;
    if (!strong) _floor = .85 * _floor + .15 * rms.clamp(0, 7);
    if (_peaks < 2) return;
    _lastProbe = now;
    _probing = true;
    _settle = Timer(const Duration(milliseconds: 150), () => _settled = true);
    onProbe?.call(true);
    _expiry = Timer(const Duration(milliseconds: 640), _clearProbe);
  }

  void _clearProbe() {
    _expiry?.cancel();
    _settle?.cancel();
    _confirmed = false;
    _settled = false;
    _peaks = 0;
    if (_probing) onProbe?.call(false);
    _probing = false;
  }

  // Recognition sometimes returns a single transcript containing the end
  // of the speaker output followed by the user's interjection.
  static String withoutEcho(String words, String spoken) {
    final plain = _plain(words);
    final ref = ' ${_plain(spoken)} ';
    if (plain.isEmpty || ref.contains(' $plain ')) return '';
    final parts = words.split(RegExp(r'\s+'));
    for (var i = parts.length - 1; i >= 2; --i) {
      if (ref.contains(' ${_plain(parts.take(i).join(' '))} ')) {
        return parts.skip(i).join(' ');
      }
    }
    return isEcho(words, spoken) ? '' : words;
  }

  static bool isStop(String text) => const {
        'stop',
        'stop talking',
        'stop speaking',
        'jarvis stop',
        'quiet',
        'pause',
        'நிறுத்து',
        'நிறுத்துங்கள்',
        'നിർത്തൂ',
        'നിർത്തുക'
      }.contains(_plain(text));

  Timer? _pause, _restart, _inactivity, _continuation;
  String _prefix = '';
  int _cycle = 0, _errors = 0;
  bool _open = false, _accepting = false;
  String _text = '', _recentOutput = '';
  DateTime? _outputAt;
  bool get active => _open;

  void start() {
    if (_open) return;
    _open = true;
    _renew();
    unawaited(_begin());
  }

  void _renew() {
    _inactivity?.cancel();
    _inactivity = Timer(const Duration(seconds: 90),
        () => stop('Live voice ended after a quiet spell.'));
  }

  Future<void> _begin() async {
    if (!_open) return;
    if (!foreground()) {
      stop();
      return;
    }
    final id = ++_cycle;
    _accepting = true;
    _closing = false;
    // Some Android services decline listen() without a status or exception.
    if (isListening != null) {
      _startup = Timer(const Duration(milliseconds: 750), () {
        if (_open &&
            id == _cycle &&
            _accepting &&
            !_closing &&
            _text.isEmpty &&
            !isListening!()) {
          done(error: true);
        }
      });
    }
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 48), () {
      if (_open && id == _cycle && _accepting) done(error: true);
    });
    _text = '';
    try {
      await listen((words, finalResult) {
        if (!_open || !_accepting || id != _cycle) return;
        if (!foreground()) {
          stop();
          return;
        }
        var candidate = words.trim();
        if (candidate.isEmpty) return;
        final speaking = playback();
        if (speaking.isNotEmpty) {
          _outputAt = DateTime.now();
          _recentOutput = speaking;
        }
        final echoWindow = _outputAt != null &&
            DateTime.now().difference(_outputAt!).inMilliseconds < 1400;
        _startup?.cancel();
        // A deliberate stop backed by sustained input takes priority
        // even if "stop" happens to appear in the output buffer.
        if (echoWindow && !(_confirmed && isStop(candidate))) {
          candidate = withoutEcho(candidate, _recentOutput);
          if (candidate.isEmpty) return;
        }
        // Accept the first real word, including a one-word interruption.
        // Do not wait for Android's end-of-speech result to stop the mixer.
        // Android sometimes finalises a single word at the first pause.
        // Keep the next recogniser cycle open for the rest of that sentence.
        if (_prefix.isNotEmpty) {
          _continuation?.cancel();
          if (_plain(candidate).split(' ').first != _plain(_prefix)) {
            candidate = '$_prefix $candidate';
          }
        }
        if (_text == candidate && !finalResult) return;
        _errors = 0;
        _renew();
        _text = candidate;
        partial(candidate);
        _clearProbe();
        if (!_open || id != _cycle) return;
        _schedule(id, finalResult ? 200 : 1450);
      });
    } catch (_) {
      if (_open && id == _cycle) done(error: true);
    }
  }

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r"[^\p{L}\p{M}\p{N}]+", unicode: true), ' ')
      .trim();
  static bool isEcho(String words, String spoken) {
    final a = _plain(words), b = _plain(spoken);
    if (a.isEmpty) return true;
    if (b.isEmpty) return false;
    if (' $b '.contains(' $a ')) return true;
    final parts = a.split(' ');
    if (parts.length < 3) return false;
    final output = b.split(' ');
    for (int i = 0; i < output.length; i++) {
      final window = output.skip(i).take(parts.length + 2).toSet();
      if (parts.where(window.contains).length / parts.length >= .8) return true;
    }
    return false;
  }

  void _schedule(int id, int ms) {
    _pause?.cancel();
    _pause = Timer(Duration(milliseconds: ms), () => _finish(id));
  }

  void done({bool error = false, bool permanent = false}) {
    if (!_open || !_accepting) return;
    if (permanent) {
      stop('Check microphone permission and speech language.');
      return;
    }
    if (_closing) return;
    _closing = true;
    _startup?.cancel();
    if (error && ++_errors >= 4) {
      stop('Live voice paused. Check Android speech recognition.');
      return;
    }
    // Android may send notListening before the last corrected transcript.
    if (_pause?.isActive != true) _schedule(_cycle, error ? 100 : 220);
  }

  Future<void> _finish(int id) async {
    if (!_open || !_accepting || id != _cycle) return;
    _accepting = false;
    _startup?.cancel();
    _watchdog?.cancel();
    _clearProbe();
    final words = _text;
    _text = '';
    try {
      await cancel().timeout(const Duration(milliseconds: 550));
    } catch (_) {}
    if (!_open || id != _cycle) return;
    if (!foreground()) {
      stop();
      return;
    }
    if (words.isNotEmpty &&
        !words.contains(' ') &&
        _prefix.isEmpty &&
        !isStop(words)) {
      _prefix = words;
      _continuation = Timer(const Duration(milliseconds: 1900), () {
        if (!_open || _prefix.isEmpty || _text.isNotEmpty) return;
        if (!foreground()) {
          stop();
          return;
        }
        final single = _prefix;
        _prefix = '';
        _submit(single);
      });
    } else if (words.isNotEmpty) {
      _prefix = '';
      _submit(words);
    }
    if (!_open || id != _cycle) return;
    _restart = Timer(
        Duration(milliseconds: _errors == 0 ? 75 : 350 * _errors), _begin);
  }

  void _submit(String words) {
    unawaited(submit(words).catchError((Object _) {
      stop('Could not finish the voice turn. Please try again.');
    }));
  }

  void stop([String? message]) {
    if (!_open) return;
    _open = false;
    _accepting = false;
    _cycle++;
    _pause?.cancel();
    _restart?.cancel();
    _inactivity?.cancel();
    _startup?.cancel();
    _watchdog?.cancel();
    _clearProbe();
    _continuation?.cancel();
    _prefix = '';
    unawaited(cancel().catchError((_) {}));
    ended(message);
  }
}
