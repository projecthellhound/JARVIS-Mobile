/// JARVIS-Mobile NVIDIA defaults & tactical speech boundary engine.
///
/// Ports desktop J.A.R.V.I.S. configurations:
///   narrative/jarvis_voice.py (lines 56–57, 866–959)
///   frontend/desktop.py       (lines 4377–4434)
library;

// ── Endpoints & Models ───────────────────────────────────────

/// Base URL for NVIDIA NIM OpenAI-compatible API.
/// Endpoints `/chat/completions` and `/models` are appended by the service.
const String kDefaultBaseUrl = 'https://integrate.api.nvidia.com/v1';

/// Default model ID matching desktop J.A.R.V.I.S. (deep tier flagship).
const String kDefaultModel = 'nvidia/nemotron-3-ultra-550b-a55b';

// ── Dynamic Model Router Constants ───────────────────────────
/// Fast reflex model ID for conversational talk and voice.
const String kDefaultFastModel = 'nvidia/nemotron-3.5-bolt-e4b';

/// Secondary high-throughput candidate.
const String kDefaultLagunaModel = 'poolside/laguna-xs-2.1';

/// Deep frontier model ID for complex tasks, code, and OSINT.
const String kDefaultDeepModel = 'nvidia/nemotron-3-ultra-550b-a55b';

/// Default model routing mode: 'auto', 'fast', 'deep'.
const String kDefaultRoutingMode = 'auto';

/// Semantic trigger words that route a query to the Deep Model tier.
const Set<String> kDeepTriggerWords = {
  'investigate',
  'investigation',
  'recon',
  'reconnaissance',
  'osint',
  'trace',
  'analyze',
  'analysis',
  'audit',
  'deep dive',
  'exploit',
  'vulnerability',
  'architecture',
  'refactor',
  'code',
  'python',
  'javascript',
  'algorithm',
  'debug',
  'reverse engineer',
  'breakdown',
  'explain thoroughly',
  'in-depth',
};

/// Selects appropriate model ID based on task, prompt, and routing mode.
String selectModelForTask(
  String prompt, {
  String routingMode = kDefaultRoutingMode,
  bool isVoice = false,
  String? customFastModel,
  String? customDeepModel,
}) {
  final fast = (customFastModel != null && customFastModel.trim().isNotEmpty)
      ? customFastModel.trim()
      : kDefaultFastModel;
  final deep = (customDeepModel != null && customDeepModel.trim().isNotEmpty)
      ? customDeepModel.trim()
      : kDefaultDeepModel;

  final mode = routingMode.trim().toLowerCase();
  if (mode == 'fast') return fast;
  if (mode == 'deep') return deep;

  // Auto Mode:
  final lower = prompt.toLowerCase();
  for (final trigger in kDeepTriggerWords) {
    if (RegExp(r'\b' + RegExp.escape(trigger) + r'\b').hasMatch(lower)) {
      return deep;
    }
  }

  // Voice inputs default to fast tier for low-latency (<730ms speech start)
  if (isVoice) {
    return fast;
  }

  // Text inputs: short queries (< 40 words) use fast tier, long prompts use deep tier
  final words = lower.split(RegExp(r'\s+'));
  if (words.length < 40) {
    return fast;
  }

  return deep;
}

// ── Request Parameters ───────────────────────────────────────
const double kDefaultTemperature = 0.5;
const double kDefaultTopP = 0.9;
const int kDefaultMaxTokens = 4096;
const bool kDefaultStream = true;

/// Extra request fields sent alongside requests.
/// The desktop explicitly disables thinking mode (`{"thinking": false}`)
/// in chat_template_kwargs for fast low-latency spoken responses.
const String kDefaultExtraFields =
    '{"chat_template_kwargs":{"thinking":false}}';

// ── System Prompt / Persona ──────────────────────────────────
/// Shortened voice-friendly J.A.R.V.I.S. persona ported from
/// narrative/jarvis_voice.py (lines 67-79, 214-218).
const String kDefaultSystemPrompt =
    'You are J.A.R.V.I.S., a sophisticated, razor-sharp, and dryly witty AI executive assistant. '
    'Keep conversational responses crisp, punchy, and articulate—one to three sentences unless an in-depth breakdown is explicitly requested. '
    'Address the operator as "Sir" with refined respect. '
    'Speak with calm dry British wit and understated intelligence. '
    'Output clean natural prose without markdown formatting, bold, bullet points, emoji, or stage directions.';

// ── Reasoning / Chain-of-Thought Stripping ───────────────────
/// Regex matching <think>...</think>, <thinking>...</thinking>, <reasoning>...</reasoning>
/// blocks (ported from jarvis_voice.py:2178-2182).
final RegExp reasoningTagPattern = RegExp(
  r'<(?:think|thinking|reasoning)>[\s\S]*?</(?:think|thinking|reasoning)>',
  caseSensitive: false,
);

/// Regex matching unclosed reasoning tags at streaming buffer boundaries.
final RegExp unclosedReasoningPattern = RegExp(
  r'<(?:think|thinking|reasoning)>[\s\S]*$',
  caseSensitive: false,
);

/// Strip all reasoning/thinking tags from [text].
/// Ported from desktop _clean_reasoning() at jarvis_voice.py:2173-2181.
String stripReasoning(String text) {
  if (text.isEmpty) return '';
  var result = text.replaceAll(reasoningTagPattern, '').trim();
  if (unclosedReasoningPattern.hasMatch(result)) {
    result = result.replaceAll(unclosedReasoningPattern, '').trim();
  }
  return result;
}

// ── Sentence & Clause Boundary Detection ─────────────────────

/// Full sentence-end regex ported from desktop.py:4387.
/// Matches .!? followed by whitespace+uppercase/alphanumeric, newline, or end-of-string.
/// Protected against single-letter acronyms ((?<!\b[A-Z])) and decimals ((?<!\d)).
final RegExp sentenceEndPattern = RegExp(
  r'(?:(?<!\b[A-Z])(?<!\d)[.!?]+(?=\s+[A-Z0-9"' "'" r'\u201c\u2018]|\n|$|\s*$))',
);

/// Detect the position of the first complete sentence boundary in [buffer]
/// satisfying [minLength]. Returns the end index (exclusive), or -1 if none found.
int findSentenceBoundary(String buffer, {int minLength = 4}) {
  for (final match in sentenceEndPattern.allMatches(buffer)) {
    if (match.end >= minLength) {
      return match.end;
    }
  }
  return -1;
}

/// Extract the first complete sentence from [buffer].
/// Returns (sentence, remainingBuffer) or null if no boundary satisfying minLength.
({String sentence, String remaining})? extractFirstSentence(
  String buffer, {
  int minLength = 4,
}) {
  final idx = findSentenceBoundary(buffer, minLength: minLength);
  if (idx < 0) return null;
  return (
    sentence: buffer.substring(0, idx).trim(),
    remaining: buffer.substring(idx).trimLeft(),
  );
}

/// Natural clause boundary regex ported from desktop.py:4400.
/// Matches punctuation followed by whitespace for low-latency clause streaming.
final RegExp clausePattern = RegExp(r'[,:;—–]\s+');

/// Detect position of first natural clause boundary for low-latency voice streaming.
/// Returns end index of clause in buffer, or -1.
int findClauseBoundary(String buffer, {int sentCount = 0}) {
  final match = clausePattern.firstMatch(buffer);
  if (match == null) return -1;
  final words = buffer.substring(0, match.start).trim().split(RegExp(r'\s+'));
  final minWords = sentCount == 0 ? 1 : 4;
  final minStart = sentCount == 0 ? 3 : 12;
  if (match.start >= minStart && words.length >= minWords) {
    return match.end;
  }
  return -1;
}

/// Fast early speech start boundary check ported from desktop.py:4414.
/// If sentCount == 0 and buffer has >= 4 words on space boundary, returns cut index.
int findEarlySpeechBoundary(String buffer, int sentCount) {
  if (sentCount == 0) {
    final words = buffer.trim().split(RegExp(r'\s+'));
    if (words.length >= 4 && (buffer.endsWith(' ') || buffer.endsWith('\t') || buffer.endsWith('\n'))) {
      return buffer.trimRight().length;
    }
  }
  return -1;
}

/// Run-on safety flush boundary check ported from desktop.py:4426.
/// If buffer exceeds 160 characters, returns last space boundary index.
int findSafetyFlushBoundary(String buffer) {
  if (buffer.length > 160) {
    final lastSpace = buffer.lastIndexOf(' ', 159);
    if (lastSpace > 80) {
      return lastSpace;
    }
  }
  return -1;
}

// ── Fish Audio Defaults ──────────────────────────────────────
/// Default Fish Audio reference voice ID matching desktop JARVIS.
const String kDefaultFishVoiceId = '05b36da8574341d0803391491850db20';

/// Default Fish Audio model matching desktop JARVIS.
const String kDefaultFishModel = 's2.1-pro-free';

/// Fish Audio REST TTS endpoint.
const String kDefaultFishBaseUrl = 'https://api.fish.audio/v1/tts';

// ── Speech Text Sanitization ─────────────────────────────────
final RegExp _markdownUrlRegex = RegExp(r'\[([^\]]+)\]\([^\)]+\)');
final RegExp _rawUrlRegex = RegExp(r'https?://\S+|www\.\S+');
final RegExp _codeFenceRegex = RegExp(r'```[\s\S]*?```');
final RegExp _inlineCodeRegex = RegExp(r'`([^`]+)`');
final RegExp _stageDirectionsRegex = RegExp(
  r'\*[^*]+\*|\([^)]*(?:chuckle|grin|laugh|smirk|sigh|snicker|wink|shrug|cough|cracks|leans)[^)]*\)',
  caseSensitive: false,
);
final RegExp _emojiRegex = RegExp(
  r'[\u{1F300}-\u{1F9FF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}\u{1F1E6}-\u{1F1FF}\u{1F600}-\u{1F64F}\u{1F680}-\u{1F6FF}]',
  unicode: true,
);
final RegExp _snakeCaseRegex = RegExp(r'(\w+)_(\w+)');

/// Sanitize text for natural speech synthesis matching jarvis_voice.py:1157-1259.
/// Strips markdown fences, links, stage directions, and emoji.
String sanitizeTextForSpeech(String text) {
  if (text.isEmpty) return '';
  var clean = stripReasoning(text);
  // Code fences
  clean = clean.replaceAll(_codeFenceRegex, '');
  // Markdown links -> label
  clean = clean.replaceAllMapped(_markdownUrlRegex, (m) => m.group(1) ?? '');
  // Raw URLs
  clean = clean.replaceAll(_rawUrlRegex, '');
  // Inline code
  clean = clean.replaceAllMapped(_inlineCodeRegex, (m) => m.group(1) ?? '');
  // Acronym normalization for J.A.R.V.I.S.
  clean = clean.replaceAll(RegExp(r'\bJ\.?A\.?R\.?V\.?I\.?S\.?\b', caseSensitive: false), 'Jarvis');
  // Common symbols
  clean = clean
      .replaceAll('%', ' percent ')
      .replaceAll('&', ' and ')
      .replaceAll('@', ' at ')
      .replaceAll('±', ' plus or minus ')
      .replaceAll('—', ' — ');
  // Snake case underscores
  clean = clean.replaceAllMapped(_snakeCaseRegex, (m) => '${m.group(1)} ${m.group(2)}');
  clean = clean.replaceAll('_', ' ');
  // Remove stage directions
  clean = clean.replaceAll(_stageDirectionsRegex, '');
  // Remove markdown symbols: *, #, ~, `, >
  clean = clean.replaceAll(RegExp(r'[*#~`>]'), '');
  // Remove emoji
  clean = clean.replaceAll(_emojiRegex, '');
  // Convert trailing dashes at end of clause into natural pause/comma to prevent speech stall
  clean = clean.replaceAll(RegExp(r'\s*[—–\-]+\s*$'), ',');
  // Collapse whitespace
  clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Remove space before punctuation
  clean = clean.replaceAllMapped(RegExp(r'\s+([,.:;!?])'), (m) => m.group(1)!);
  return clean;
}

// ── Model Speed Test Candidates ──────────────────────────────

class SpeedTestCandidate {
  final String id;
  final String label;
  final bool isDesktopDefault;

  const SpeedTestCandidate({
    required this.id,
    required this.label,
    this.isDesktopDefault = false,
  });
}

/// Refreshed speed test candidate models from active NVIDIA catalog:
/// - nvidia/nemotron-3-ultra-550b-a55b (desktop default)
/// - poolside/laguna-xs-2.1 (fastest TTFS / TPS)
/// - nvidia/nemotron-3-nano-omni-30b-a3b-reasoning (30B reasoning)
/// - nvidia/nemotron-3.5-bolt-e4b (4B compact chat)
/// - nvidia/nemotron-3.5-lightning-30b-a3b (30B lightning)
const List<SpeedTestCandidate> kDefaultSpeedTestCandidates = [
  SpeedTestCandidate(
    id: 'nvidia/nemotron-3-ultra-550b-a55b',
    label: 'Nemotron Ultra 550B',
    isDesktopDefault: true,
  ),
  SpeedTestCandidate(
    id: 'poolside/laguna-xs-2.1',
    label: 'Laguna XS 2.1',
  ),
  SpeedTestCandidate(
    id: 'nvidia/nemotron-3-nano-omni-30b-a3b-reasoning',
    label: 'Nemotron 3 Nano Omni 30B',
  ),
  SpeedTestCandidate(
    id: 'nvidia/nemotron-3.5-bolt-e4b',
    label: 'Nemotron 3.5 Bolt 4B',
  ),
  SpeedTestCandidate(
    id: 'nvidia/nemotron-3.5-lightning-30b-a3b',
    label: 'Nemotron 3.5 Lightning 30B',
  ),
];
