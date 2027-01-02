import 'dart:convert';
import 'package:http/http.dart' as http;
import '../nvidia_defaults.dart';

const fishAuto = 'auto';
const fishPaid = 's3-pro';
const fishDirection = '[calm, dryly witty] ';
const fishFallbackNotice = 'Fish Pro is unavailable. Trying the free voice.';
const fishLegacyFree = 's2.1-pro-free';

bool localFishRate(String model) =>
    model == kDefaultFishModel || model == fishLegacyFree;
bool fishDenied(int? code) => const {401, 402, 403}.contains(code);

/// REST and live audio must agree on which end owns tempo control.
Map<String, Object> fishOptions(String model, double speed) => {
      'model': model,
      'latency': 'balanced',
      'normalize': true,
      'chunk_length': 150,
      if (!localFishRate(model))
        'prosody': {'speed': speed.clamp(kMinSpeechSpeed, kMaxSpeechSpeed)},
      if (model == 's2-pro-free' || model == fishLegacyFree) ...{
        'temperature': .42,
        'top_p': .62,
        'repetition_penalty': 1.15,
        'early_stop_threshold': .8,
      }
    };

String fishText(String text, String model, {bool first = true}) {
  final clean = sanitizeTextForSpeech(
      text.replaceFirst(RegExp(r'^(?:\[calm, dryly witty\]\s*)+'), ''));
  if (clean.isEmpty) return '';
  return (first ? fishDirection : '') + fishDelivery(clean, model);
}

/// One resolver per settings session. Auto is opt-in, because it spends API
/// credit. No credential, balance or error response is persisted here.
class FishTier {
  DateTime? _until;
  bool _paid = false;
  int _generation = 0;
  void reset() {
    _generation++;
    _until = null;
    _paid = false;
  }

  void denied() {
    reset();
    _until = DateTime.now().add(const Duration(minutes: 2));
  }

  Future<String> resolve(String choice, String key,
      {http.Client? client}) async {
    if (key.trim().isEmpty) return kDefaultFishModel;
    if (choice != fishAuto) return choice;
    if (_until?.isAfter(DateTime.now()) == true) {
      return _paid ? fishPaid : kDefaultFishModel;
    }
    final version = _generation;
    final connection = client ?? http.Client();
    var credit = false;
    try {
      final res = await connection.get(
          Uri.https('api.fish.audio', '/wallet/self/api-credit'),
          headers: {
            'Authorization': 'Bearer ${key.trim()}'
          }).timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        credit = data['has_credit'] == true &&
            (double.tryParse('${data['available_credit']}') ?? 0) > 0;
      }
    } catch (_) {
      // Never infer permission to spend from an unavailable account.
    } finally {
      if (client == null) connection.close();
    }
    if (version != _generation) return kDefaultFishModel;
    _paid = credit;
    _until = DateTime.now().add(const Duration(minutes: 2));
    return credit ? fishPaid : kDefaultFishModel;
  }
}
