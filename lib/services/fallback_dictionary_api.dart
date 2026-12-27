import 'dart:convert';
import 'dart:io';

class DictionaryApiEntry {
  const DictionaryApiEntry({
    required this.term,
    required this.phonetic,
    required this.partOfSpeech,
    required this.definition,
    required this.example,
  });

  final String term;
  final String phonetic;
  final String partOfSpeech;
  final String definition;
  final String example;
}

/// Fetches unknown English words from Free Dictionary API when offline DB has no match.
class FallbackDictionaryApi {
  const FallbackDictionaryApi();

  Future<DictionaryApiEntry?> lookupEnglish(String rawWord) async {
    final word = rawWord.trim().toLowerCase();
    if (word.isEmpty || word.contains(' ')) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse(
        'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(word)}',
      );
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty) return null;
      final first = decoded.first as Map<String, dynamic>;
      final term = (first['word'] as String?) ?? word;
      final phonetic = (first['phonetic'] as String?) ?? '';
      final meanings = (first['meanings'] as List?) ?? const [];
      if (meanings.isEmpty) return null;
      final m0 = meanings.first as Map<String, dynamic>;
      final pos = (m0['partOfSpeech'] as String?) ?? 'word';
      final defs = (m0['definitions'] as List?) ?? const [];
      final d0 = defs.isNotEmpty
          ? (defs.first as Map<String, dynamic>)
          : const <String, dynamic>{};
      final defText = (d0['definition'] as String?) ?? '';
      final exText = (d0['example'] as String?) ?? '';
      if (defText.isEmpty) return null;
      return DictionaryApiEntry(
        term: term,
        phonetic: phonetic,
        partOfSpeech: pos,
        definition: defText,
        example: exText,
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }
}
