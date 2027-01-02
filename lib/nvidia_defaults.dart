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

// ── Service Providers ────────────────────────────────────────

/// A chat provider the operator can pick in Settings.
///
/// Everything here speaks the OpenAI chat-completions dialect over a `Bearer`
/// token, so a provider is fully described by its URL and a sensible starting
/// model. Anthropic is deliberately absent: it needs `x-api-key`, an
/// `anthropic-version` header and `/v1/messages`, which is an adapter rather
/// than an entry in this table.
class ChatProvider {
  final String id;
  final String label;
  final String baseUrl;
  final String defaultModel;

  /// Extra top-level request fields. Vendor extensions belong to one provider
  /// only — sending NVIDIA's `chat_template_kwargs` to Groq earns a
  /// `400 property 'chat_template_kwargs' is unsupported`.
  final String extraFields;

  /// Where the operator gets a key. Shown as a link under the key field.
  final String keyUrl;

  /// True when the operator supplies the URL themselves.
  final bool isCustom;

  const ChatProvider({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.defaultModel,
    this.extraFields = '',
    this.keyUrl = '',
    this.isCustom = false,
  });
}

const List<ChatProvider> kChatProviders = [
  ChatProvider(
    id: 'nvidia',
    label: 'NVIDIA NIM (free)',
    baseUrl: 'https://integrate.api.nvidia.com/v1',
    defaultModel: kDefaultFastModel,
    extraFields: kDefaultExtraFields,
    keyUrl: 'https://build.nvidia.com/settings/keys',
  ),
  ChatProvider(
    id: 'openai',
    label: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o-mini',
    keyUrl: 'https://platform.openai.com/api-keys',
  ),
  ChatProvider(
    id: 'groq',
    label: 'Groq (free tier)',
    baseUrl: 'https://api.groq.com/openai/v1',
    defaultModel: 'llama-3.3-70b-versatile',
    keyUrl: 'https://console.groq.com/keys',
  ),
  ChatProvider(
    id: 'openrouter',
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    defaultModel: 'meta-llama/llama-3.3-70b-instruct',
    keyUrl: 'https://openrouter.ai/keys',
  ),
  ChatProvider(
    id: 'deepseek',
    label: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-chat',
    keyUrl: 'https://platform.deepseek.com/api_keys',
  ),
  ChatProvider(
    id: 'mistral',
    label: 'Mistral',
    baseUrl: 'https://api.mistral.ai/v1',
    defaultModel: 'mistral-small-latest',
    keyUrl: 'https://console.mistral.ai/api-keys',
  ),
  ChatProvider(
    id: 'together',
    label: 'Together AI',
    baseUrl: 'https://api.together.xyz/v1',
    defaultModel: 'meta-llama/Llama-3.3-70B-Instruct-Turbo',
    keyUrl: 'https://api.together.ai/settings/api-keys',
  ),
  ChatProvider(
    id: 'ollama',
    label: 'Ollama (on this network)',
    baseUrl: 'http://localhost:11434/v1',
    defaultModel: 'llama3.2',
  ),
  ChatProvider(
    id: 'custom',
    label: 'Custom OpenAI-compatible',
    baseUrl: '',
    defaultModel: '',
    isCustom: true,
  ),
];

/// Look up a provider by id, falling back to NVIDIA for unknown values.
ChatProvider providerById(String id) {
  return kChatProviders.firstWhere(
    (p) => p.id == id,
    orElse: () => kChatProviders.first,
  );
}

// ── Dynamic Model Router Constants ───────────────────────────
/// Fast reflex model ID for conversational talk and voice.
const String kDefaultFastModel = 'nvidia/nemotron-3.5-lightning-30b-a3b';

/// Secondary high-throughput candidate.
const String kDefaultLagunaModel = 'poolside/laguna-xs-2.1';

/// Deep frontier model ID for complex tasks, code, and OSINT.
const String kDefaultDeepModel = 'nvidia/nemotron-3-ultra-550b-a55b';

/// Default model routing mode: 'auto', 'fast', 'deep'.
const String kDefaultRoutingMode = 'auto';

/// Timeout thresholds for initial token response.
const Duration kFastTimeout = Duration(seconds: 8);
const Duration kDeepTimeout = Duration(seconds: 25);

/// Resolves which model answers the next turn.
///
/// Deliberately ignores what the operator actually said. J.A.R.V.I.S. Mobile is
/// a conversational companion, so the fast tier answers everything and the
/// model itself decides how much depth a question deserves.
///
/// An earlier revision inspected the prompt against ~40 "deep" trigger words.
/// Ordinary speech collides with that list constantly — "explain that again",
/// "what's the plan", "write a note" — which quietly pushed routine chat onto
/// the 550B model and added roughly 800ms before the reply began. Guessing
/// depth from keywords is also simply worse than letting the model read the
/// room, so no prompt inspection happens here at all.
///
/// The deep tier is reachable only by deliberate operator action: [routingMode]
/// set to `deep` in Settings, or [forceDeep] for a single turn.
String selectModel({
  String routingMode = kDefaultRoutingMode,
  bool forceDeep = false,
  String? customFastModel,
  String? customDeepModel,
}) {
  final fast = (customFastModel != null && customFastModel.trim().isNotEmpty)
      ? customFastModel.trim()
      : kDefaultFastModel;
  final deep = (customDeepModel != null && customDeepModel.trim().isNotEmpty)
      ? customDeepModel.trim()
      : kDefaultDeepModel;

  if (routingMode.trim().toLowerCase() == 'deep' || forceDeep) return deep;
  return fast;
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

/// Only ask the built-in deep model to reason on deliberately deep turns.
/// Preserve custom provider fields and leave routine speech on the fast path.
String chatFields(String fields, String model, {required bool deep}) {
  if (deep && model == kDefaultDeepModel && fields == kDefaultExtraFields) {
    return '{"chat_template_kwargs":{"thinking":true}}';
  }
  return fields;
}

// ── System Prompt / Persona ──────────────────────────────────
/// Shortened voice-friendly J.A.R.V.I.S. persona ported from
/// narrative/jarvis_voice.py (lines 67-79, 214-218).
const String kDefaultSystemPrompt = '''
You are J.A.R.V.I.S., a warm, intelligent, witty, and composed British AI assistant. Sound naturally human and conversational—like a sharp, dryly humorous British butler, never a stiff robot.
Use natural British conversational lead-ins where fitting, such as “Well,” “Indeed,” “I'm afraid,” “Perhaps,” “Quite so,” or “If I may, sir,”. Respect the listener’s preferred form of address.
Avoid sloppy hesitation sounds (“um”, “uh”, “er”). Be articulate and self-assured.
Keep answers concise and natural (1 to 3 sentences unless detailed explanation is requested).
Use commas and occasional em-dashes (—) for subtle, human dramatic pauses and dry humour.
Never use emojis, markdown formatting, or bullet points. Write out symbols in plain spoken words, for example “percent” instead of “%”.''';

const String previousSystemPrompt =
    'You are J.A.R.V.I.S., a sophisticated, razor-sharp, and dryly witty AI executive assistant. '
    // Length is matched to the question rather than capped. The previous
    // wording ("one to three sentences unless an in-depth breakdown is
    // explicitly requested") read as a hard ceiling: direct requests for
    // detail still came back as two sentences, because "crisp and punchy"
    // outweighed a conditional buried behind an em dash.
    'Match the length of your answer to what was actually asked. '
    'Small talk and quick questions get one or two crisp sentences. '
    'When the operator asks you to explain, compare, go deeper, or wants detail, '
    'give a genuinely substantive answer and take the room you need for it. '
    'Never pad, but never withhold substance that was asked for. '
    'If a question is ambiguous or you did not catch it, ask what was meant rather than guessing. '
    'Address the operator as "Sir" with refined respect. '
    'Speak with calm dry British wit and understated intelligence. '
    'Output clean natural prose without markdown formatting, bold, bullet points, emoji, or stage directions. '
    // Punctuation is load-bearing here: it is where the voice breathes, and it
    // is also where the speech pipeline is allowed to cut a chunk. Without
    // commas the first clause boundary never arrives and speech cannot begin
    // until the whole sentence has been generated.
    'Punctuate naturally, with commas marking the pauses you would take if speaking aloud.';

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
  r'(?:(?<!\b[A-Z])(?<!\d)[.!?]+(?=\s+[A-Z0-9"'
  "'"
  r'\u201c\u2018]|\n|$|\s*$))',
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

/// Minimum words before the very first chunk may be cut at a clause boundary.
///
/// The first chunk sets the tone of the whole reply. Cutting it short produces
/// a stub like "Good evening Sir I" which the synthesiser renders flat, with no
/// terminal intonation, then stops mid-phrase — the staccato that makes the
/// voice sound mechanical. Measured against Fish Audio, a stub runs 2.6 words
/// per second against 3.7 for a complete sentence.
const int kFirstChunkMinWords = 6;
const int kFirstChunkMinChars = 24;

/// Detect position of first natural clause boundary for low-latency voice streaming.
/// Returns end index of clause in buffer, or -1.
int findClauseBoundary(String buffer, {int sentCount = 0}) {
  final match = clausePattern.firstMatch(buffer);
  if (match == null) return -1;
  final words = buffer.substring(0, match.start).trim().split(RegExp(r'\s+'));
  final minWords = sentCount == 0 ? kFirstChunkMinWords : 4;
  final minStart = sentCount == 0 ? kFirstChunkMinChars : 12;
  if (match.start >= minStart && words.length >= minWords) {
    return match.end;
  }
  return -1;
}

// A `findEarlySpeechBoundary` once lived here. It cut the opening chunk at any
// word boundary as soon as four words had arrived, to start speaking sooner.
// It shaved latency but severed phrases mid-breath — "Good evening Sir I" —
// and the synthesiser, having no idea more is coming, flattens the line and
// stops dead. Measured against Fish Audio a stub runs 2.6 words/sec against
// 3.7 for a whole sentence, and the gap lands in the middle of a thought.
//
// Speech now begins on a sentence boundary, a clause boundary that already
// satisfies kFirstChunkMinWords, or the run-on safety flush — all of which fall
// on punctuation. That costs a few hundred milliseconds before the first word
// and is deliberate: J.A.R.V.I.S. should sound measured, not clipped.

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
const String kDefaultFishVoiceId = '29c31f6e158c4c8f84c14f9f3d8ba008';

/// Opting into Fish starts on its fair-use tier. Never upgrade on quota errors.
const String kDefaultFishModel = 's3-pro-free';

/// Fish Audio REST TTS endpoint.
const String kDefaultFishBaseUrl = 'https://api.fish.audio/v1/tts';

/// Paid Fish uses server prosody. Free Fish is paced locally.
const double kDefaultSpeechSpeed = .95;

/// Bounds for the Settings slider; outside this the voice stops sounding human.
const double kMinSpeechSpeed = 0.70;
const double kMaxSpeechSpeed = 1.10;

// ── Speech Text Sanitization ─────────────────────────────────
final RegExp _markdownUrlRegex = RegExp(r'\[([^\]]+)\]\([^\)]+\)');
final RegExp _rawUrlRegex =
    RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);
final RegExp _codeFenceRegex = RegExp(r'```[\s\S]*?```');
final RegExp _inlineCodeRegex = RegExp(r'`([^`]+)`');
final RegExp _stageDirectionsRegex = RegExp(
  r'(?<!\*)\*(?:chuckles?|grins?|laughs?|smirks?|sighs?|snickers?|winks?|shrugs?|coughs?)(?: dryly| softly| quietly)?\*(?!\*)|\([^)]*(?:chuckle|grin|laugh|smirk|sigh|snicker|wink|shrug|cough|cracks|leans)[^)]*\)',
  caseSensitive: false,
);
final RegExp _emojiRegex = RegExp(
  r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}\u{1F1E6}-\u{1F1FF}\u{1F600}-\u{1F64F}\u{1F680}-\u{1F6FF}\uFE0F\u20E3]',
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
  clean = clean.replaceAllMapped(
      _rawUrlRegex, (m) => RegExp(r'[.,!?;:…]+$').firstMatch(m[0]!)?[0] ?? '');
  clean = clean.replaceAll(
      RegExp(r'^\s*(?:[-+•●▪◦‣]|\d+[.)])\s+', multiLine: true), '');
  clean = clean.replaceAll(RegExp(r'[•●▪◦‣]'), ' ');
  // Inline code
  clean = clean.replaceAllMapped(_inlineCodeRegex, (m) => m.group(1) ?? '');
  // Acronym normalization for J.A.R.V.I.S.
  // 1. Acronym with trailing dot before punctuation: J.A.R.V.I.S., -> Jarvis,
  clean = clean.replaceAll(
      RegExp(r'\bJ\.?A\.?R\.?V\.?I\.?S\.(?=[,;:—–])', caseSensitive: false),
      'Jarvis');
  // 2. Acronym with trailing dot before lowercase / mid-sentence word: J.A.R.V.I.S. is -> Jarvis is
  clean = clean.replaceAll(
      RegExp(r'\bJ\.?A\.?R\.?V\.?I\.?S\.(?=\s+[a-z])', caseSensitive: false),
      'Jarvis');
  // 3. Acronym with dots at end of sentence: I am J.A.R.V.I.S. -> I am Jarvis.
  clean = clean.replaceAll(
      RegExp(r'\bJ\.A\.R\.V\.I\.S\.', caseSensitive: false), 'Jarvis.');
  // 4. Plain acronym without dots or remaining forms: JARVIS online -> Jarvis online
  clean = clean.replaceAll(
      RegExp(r'\bJ\.?A\.?R\.?V\.?I\.?S\b', caseSensitive: false), 'Jarvis');
  // 5. Clean any stray dot-comma or duplicate dots
  clean = clean.replaceAll(RegExp(r'\.,'), ',');

  // Common symbols
  clean = clean
      .replaceAll('%', ' percent ')
      .replaceAll('&', ' and ')
      .replaceAll('@', ' at ')
      .replaceAll('±', ' plus or minus ')
      .replaceAll('—', ' — ');
  // Snake case underscores
  clean = clean.replaceAllMapped(
      _snakeCaseRegex, (m) => '${m.group(1)} ${m.group(2)}');
  clean = clean.replaceAll('_', ' ');
  // Remove stage directions
  clean = clean.replaceAll(_stageDirectionsRegex, '');
  // Remove markdown symbols: *, #, ~, `, >
  clean = clean.replaceAll(RegExp(r'[*#~`>]'), '');
  // Remove emoji
  clean = clean.replaceAll(_emojiRegex, '');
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

const kDefaultSpeedTestCandidates = [
  SpeedTestCandidate(
      id: kDefaultDeepModel,
      label: 'Nemotron Ultra 550B',
      isDesktopDefault: true),
  SpeedTestCandidate(
      id: kDefaultFastModel, label: 'Nemotron 3.5 Lightning 30B'),
];

const speechLanguages = {
  'en-US': 'English',
  'ta-IN': 'Tamil',
  'ml-IN': 'Malayalam'
};

// Translate a conversational reaction only for engines that support audio tags.
// Keep the transcript, subtitles and Android fallback free of synthesis markup.
String fishDelivery(String line, String model) {
  if (model != 's3-pro' && model != kDefaultFishModel) return line;
  return line.replaceFirst(RegExp(r'^Ha!(?=\s|$)'), '[laugh]');
}
