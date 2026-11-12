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

/// Default model ID matching desktop J.A.R.V.I.S.
const String kDefaultModel = 'nvidia/nemotron-3-ultra-550b-a55b';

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

/// Candidate list updated per STEP 5 requirements:
/// - nvidia/nemotron-3-ultra-550b-a55b (desktop default)
/// - nvidia/nemotron-mini-4b-instruct
/// - google/gemma-3n-e2b-it
/// - nvidia/nvidia-nemotron-nano-9b-v2
/// - mistralai/mistral-nemotron
const List<SpeedTestCandidate> kDefaultSpeedTestCandidates = [
  SpeedTestCandidate(
    id: 'nvidia/nemotron-3-ultra-550b-a55b',
    label: 'Nemotron Ultra 550B',
    isDesktopDefault: true,
  ),
  SpeedTestCandidate(
    id: 'nvidia/nemotron-mini-4b-instruct',
    label: 'Nemotron Mini 4B',
  ),
  SpeedTestCandidate(
    id: 'google/gemma-3n-e2b-it',
    label: 'Gemma 3n 2B',
  ),
  SpeedTestCandidate(
    id: 'nvidia/nvidia-nemotron-nano-9b-v2',
    label: 'Nemotron Nano 9B',
  ),
  SpeedTestCandidate(
    id: 'mistralai/mistral-nemotron',
    label: 'Mistral Nemotron',
  ),
];
