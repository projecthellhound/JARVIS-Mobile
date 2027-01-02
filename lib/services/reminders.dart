import 'fish_profile.dart';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'assistant_tools.dart';
import 'english_speech.dart';
import 'fish_audio_service.dart';
import 'settings_service.dart';

/// Keep speech in the app's private directory, ready for offline delivery.
/// No API key or email content crosses into the Android scheduler.
class Reminders {
  static const mailText =
      'There’s a possible update on your job application. Please check Gmail.';
  static const channel = AssistantTool.channel;
  static Uint8List wav(Uint8List bytes, int hz) {
    final out = ByteData(44);
    void tag(int i, String name) {
      out.buffer.asUint8List().setAll(i, name.codeUnits);
    }

    void short(int i, int n) => out.setUint16(i, n, Endian.little);
    void word(int i, int n) => out.setUint32(i, n, Endian.little);
    tag(0, 'RIFF');
    word(4, 36 + bytes.length);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    word(16, 16);
    short(20, 1);
    short(22, 1);
    word(24, hz);
    word(28, hz * 2);
    short(32, 2);
    short(34, 16);
    tag(36, 'data');
    word(40, bytes.length);
    return (BytesBuilder()
          ..add(out.buffer.asUint8List())
          ..add(bytes))
        .takeBytes();
  }

  static Future<({Uint8List audio, double rate})> render(
      SettingsService settings, String line) async {
    final lang = speechLanguage(line, await settings.getSttLanguage());
    final provider = await settings.speechProvider();
    final speed = await settings.getSpeechSpeed();
    if (lang == 'en' && provider != 'offline') {
      final client = http.Client();
      try {
        if (provider == 'fish' && !await settings.isFishDailyCapReached()) {
          final key = await settings.getFishApiKey();
          final model = await settings.fishTier
              .resolve(await settings.getFishModel(), key);
          final clip = await FishAudioService(client: client).render(
              apiKey: key,
              onFree: settings.fishTier.denied,
              text: line,
              voiceId: await settings.getFishVoiceId(),
              model: model,
              speed: speed);
          if (clip.bytes.length > 128) {
            await settings.recordFishUsage(line.length);
            return (
              audio: clip.bytes,
              rate: localFishRate(clip.model) ? speed : 1.0
            );
          }
        } else if (provider == 'eleven') {
          final v = await settings.elevenVoice();
          final pcm = BytesBuilder();
          await for (final chunk in elevenSpeech(
              client,
              await settings.elevenKey(),
              v.isEmpty ? defaultElevenVoice : v,
              line,
              speed)) {
            pcm.add(chunk);
          }
          if (pcm.length > 128) {
            return (audio: wav(pcm.takeBytes(), 24000), rate: 1.0);
          }
        }
      } catch (_) {
        // Use the user's downloaded voice if cloud synthesis fails.
      } finally {
        client.close();
      }
    }
    final clip =
        await offlineChannel.invokeMapMethod<String, dynamic>('synthesize', {
      'text': line,
      'language': lang,
      'voice': await settings.playbackVoice(lang),
      'speed': speed
    }).timeout(const Duration(seconds: 20));
    return (
      audio: wav(clip!['pcm'] as Uint8List, clip['rate'] as int),
      rate: 1.0
    );
  }

  static Future<String> announcement(
      SettingsService settings, String text, bool watch) async {
    final name = await settings.getAddress();
    final prefix = name.isEmpty ? '' : '$name, ';
    final short = text.runes.length <= 85;
    return switch ((await settings.getSttLanguage()).split('-').first) {
      'ta' => watch
          ? 'வேலை விண்ணப்பம் பற்றிய தகவல் வந்திருக்கலாம். ஜிமெயிலைப் பாருங்கள்.'
          : 'நினைவூட்டல். ${short ? text : "ஜார்விஸைப் பாருங்கள்."}',
      'ml' => watch
          ? 'ജോലി അപേക്ഷയെപ്പറ്റി ഒരു അറിയിപ്പ് വന്നിട്ടുണ്ടാകാം. ജിമെയിൽ നോക്കൂ.'
          : 'ഓർമ്മപ്പെടുത്തൽ. ${short ? text : "ജാർവിസ് നോക്കൂ."}',
      _ => watch
          ? '${prefix}there’s a possible update on your job application. Please check Gmail.'
          : '${prefix}a reminder for you. ${short ? text : "Open Jarvis for the details."}'
    };
  }
}
