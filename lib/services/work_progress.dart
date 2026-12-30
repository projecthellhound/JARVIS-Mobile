import 'dart:async';

/// One pending operation. Its network request may finish during a check-in.
/// Only delivery waits for the microphone, never the work itself.
class WorkProgress {
  WorkProgress(this.stage, this.announce,
      {required this.locale,
      required this.address,
      this.speak = true,
      Duration delay = const Duration(milliseconds: 2800)}) {
    _timer = Timer(delay, () {
      if (!finished && !checking && !ready) announce(this);
    });
  }
  final String locale, address;
  final bool speak;
  final void Function(WorkProgress) announce;
  String stage;
  late Timer _timer;
  Completer<void>? _mic;
  bool finished = false, ready = false;
  Future<void>? speech;
  bool get checking => _mic != null;
  bool check() {
    if (finished || checking || ready) return false;
    _timer.cancel();
    _mic = Completer<void>();
    return true;
  }

  void resume() {
    _mic?.complete();
    _mic = null;
  }

  void cancel() {
    _timer.cancel();
    finished = true;
    resume();
  }

  Future<void> complete() async {
    ready = true;
    _timer.cancel();
    await _mic?.future;
    finished = true;
  }

  String line({bool asked = false}) {
    final resultReady = ready && stage != 'routing';
    if (locale.startsWith('ta')) {
      return resultReady
          ? 'பதில் தயார்.'
          : stage == 'search'
              ? 'இணையத்தில் தேடுகிறேன்.'
              : 'இன்னும் பார்த்துக்கொண்டிருக்கிறேன்.';
    }
    if (locale.startsWith('ml')) {
      return resultReady
          ? 'മറുപടി തയ്യാറാണ്.'
          : stage == 'search'
              ? 'ഞാൻ വെബിൽ തിരയുകയാണ്.'
              : 'ഞാൻ പരിശോധിക്കുകയാണ്.';
    }
    final name = address.isEmpty ? '' : ', $address';
    if (resultReady) return 'I have the result$name.';
    final what = switch (stage) {
      'search' => 'searching the web',
      'sources' => 'checking the search results',
      'report' => 'putting the report together',
      'weather' => 'checking the forecast',
      'wiki' => 'checking Wikipedia',
      'agenda' => 'checking your calendar',
      'gmail' => 'reviewing your inbox',
      'reason' => 'working through the details',
      'routing' => 'checking your request',
      _ => 'working on it',
    };
    return 'I’m ${asked ? "still " : ""}$what$name.';
  }
}
