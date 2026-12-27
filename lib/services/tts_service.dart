import 'dart:convert';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Hybrid Longman/DictBox-style pronunciation service:
/// 1) For single English words, plays real human MP3 recordings from
///    Free Dictionary API and caches them locally on disk with `just_audio`.
/// 2) Falls back gracefully to Android's Google TTS engine
///    (`com.google.android.tts`) with best-available natural voice selection
///    for sentences, offline use, or non-English languages.
class TtsService {
  TtsService();

  FlutterTts? _tts;
  AudioPlayer? _player;
  bool _engineConfigured = false;
  bool _slowMode = false;

  bool get slowMode => _slowMode;
  void setSlowMode(bool slow) => _slowMode = slow;

  Future<void> speak(
    String text, {
    required String languageCode,
    String? accent,
    bool? slow,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;

    final useSlow = slow ?? _slowMode;
    final targetAccent = accent == 'uk' ? 'uk' : 'us';

    // Stop any previous playback first.
    await stop();

    // 1. Try real human MP3 recording for single English words.
    if (languageCode == 'en' && !clean.contains(' ') && clean.length <= 40) {
      final playedHuman = await _tryPlayHumanAudio(
        clean,
        accent: targetAccent,
        slow: useSlow,
      );
      if (playedHuman) return;
    }

    // 2. Fallback to Google Neural TTS / system TTS.
    await _speakWithTts(
      clean,
      languageCode: languageCode,
      accent: targetAccent,
      slow: useSlow,
    );
  }

  Future<bool> _tryPlayHumanAudio(
    String word, {
    required String accent,
    required bool slow,
  }) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final cacheDir = Directory(p.join(dir.path, 'audio_cache'));
      await cacheDir.create(recursive: true);

      final safeWord = word.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9\-]'),
        '',
      );
      if (safeWord.isEmpty) return false;

      final localFile = File(p.join(cacheDir.path, '${accent}_$safeWord.mp3'));

      if (!await localFile.exists() || (await localFile.length()) < 256) {
        final audioUrl = await _fetchHumanAudioUrl(safeWord, accent: accent);
        if (audioUrl == null || audioUrl.isEmpty) return false;

        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 4);
        try {
          final req = await client.getUrl(Uri.parse(audioUrl));
          req.headers.set('User-Agent', 'LinguaFlow/1.0');
          final resp = await req.close().timeout(const Duration(seconds: 5));
          if (resp.statusCode != 200) return false;

          final tmpFile = File('${localFile.path}.tmp');
          final sink = tmpFile.openWrite();
          await resp.pipe(sink);
          await sink.flush();
          await sink.close();

          if ((await tmpFile.length()) < 256) {
            await tmpFile.delete();
            return false;
          }
          await tmpFile.rename(localFile.path);
        } finally {
          client.close(force: true);
        }
      }

      _player ??= AudioPlayer();
      await _player!.setFilePath(localFile.path);
      await _player!.setSpeed(slow ? 0.65 : 1.0);
      await _player!.play();
      return true;
    } catch (_) {
      // Safe fallback to TTS when offline or in headless tests.
      return false;
    }
  }

  Future<String?> _fetchHumanAudioUrl(
    String word, {
    required String accent,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.parse(
        'https://api.dictionaryapi.dev/api/v2/entries/en/$word',
      );
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'LinguaFlow/1.0');
      final resp = await req.close().timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty) return null;

      final candidates = <String>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final phonetics = entry['phonetics'];
        if (phonetics is! List) continue;
        for (final ph in phonetics) {
          if (ph is! Map) continue;
          final audio = (ph['audio'] as String?)?.trim() ?? '';
          if (audio.isNotEmpty) {
            candidates.add(audio.startsWith('//') ? 'https:$audio' : audio);
          }
        }
      }
      if (candidates.isEmpty) return null;

      final preferredTag = accent == 'uk' ? '-uk.' : '-us.';
      for (final url in candidates) {
        if (url.toLowerCase().contains(preferredTag)) return url;
      }
      return candidates.first;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _speakWithTts(
    String text, {
    required String languageCode,
    required String accent,
    required bool slow,
  }) async {
    try {
      _tts ??= FlutterTts();
      if (!_engineConfigured) {
        _engineConfigured = true;
        await _configurePreferredEngine(_tts!);
      }

      final locale = switch (languageCode) {
        'es' => 'es-ES',
        'hi' => 'hi-IN',
        'ar' => 'ar',
        _ => accent == 'uk' ? 'en-GB' : 'en-US',
      };

      await _tts!.setLanguage(locale);
      await _selectBestVoice(_tts!, locale);
      await _tts!.setPitch(1.0);
      await _tts!.setSpeechRate(slow ? 0.28 : 0.46);
      await _tts!.speak(text);
    } catch (_) {
      // Safe no-op in headless widget tests or emulators without TTS voices.
    }
  }

  Future<void> _configurePreferredEngine(FlutterTts tts) async {
    if (!Platform.isAndroid) return;
    try {
      final engines = await tts.getEngines;
      if (engines is List && engines.contains('com.google.android.tts')) {
        await tts.setEngine('com.google.android.tts');
      }
    } catch (_) {}
  }

  Future<void> _selectBestVoice(FlutterTts tts, String locale) async {
    try {
      final voices = await tts.getVoices;
      if (voices is! List) return;
      final normalized = locale.toLowerCase().replaceAll('_', '-');

      Map<String, String>? best;
      var bestScore = -1;
      for (final v in voices) {
        if (v is! Map) continue;
        final name = (v['name'] ?? '').toString();
        final vLoc = (v['locale'] ?? '').toString().toLowerCase().replaceAll(
          '_',
          '-',
        );
        if (!vLoc.startsWith(normalized.split('-').first)) continue;

        var score = 0;
        if (vLoc == normalized) score += 20;
        final lname = name.toLowerCase();
        if (lname.contains('network')) score += 10;
        if (lname.contains('neural') || lname.contains('wavenet')) score += 12;
        if (lname.contains('local')) score += 4;
        if (score > bestScore) {
          bestScore = score;
          best = {'name': name, 'locale': (v['locale'] ?? '').toString()};
        }
      }

      if (best != null) {
        await tts.setVoice(best);
      }
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
