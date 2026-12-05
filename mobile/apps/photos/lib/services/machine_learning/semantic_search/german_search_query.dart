/// Prepares German natural-language queries for semantic photo search.
///
/// The original German query is returned first. A conservative English
/// candidate is appended when known German words or phrases can be translated.
/// This class performs no network access and does not log query content.
class GermanSearchQuery {
  GermanSearchQuery._();

  static const Map<String, String> _phrases = {
    "am strand": "on the beach",
    "am meer": "at sea",
    "auf einer hochzeit": "at a wedding",
    "im schnee": "in the snow",
    "in den bergen": "in the mountains",
    "im wald": "in the forest",
  };

  static const Map<String, String> _words = {
    "hund": "dog",
    "hunde": "dogs",
    "katze": "cat",
    "katzen": "cats",
    "sonnenuntergang": "sunset",
    "meer": "sea",
    "menschen": "people",
    "hochzeit": "wedding",
    "familie": "family",
    "geburtstag": "birthday",
    "blume": "flower",
    "blumen": "flowers",
    "berg": "mountain",
    "berge": "mountains",
    "wald": "forest",
    "strand": "beach",
    "rotes": "red",
    "rote": "red",
    "roter": "red",
    "roten": "red",
    "blaues": "blue",
    "blaue": "blue",
    "blauer": "blue",
    "blauen": "blue",
    "auto": "car",
    "autos": "cars",
    "schnee": "snow",
    "am": "at the",
    "im": "in the",
    "auf": "on",
    "einer": "a",
  };

  /// Returns the normalized German query followed by its English alternative,
  /// if any known words or phrases were translated.
  ///
  /// Unknown words remain in the alternative. Empty queries produce no
  /// candidates.
  static List<String> prepare(String query) {
    final german = query.trim().replaceAll(RegExp(r"\s+"), " ");
    if (german.isEmpty) return const [];

    final english = _translateKnownTerms(german);
    if (english.toLowerCase() == german.toLowerCase()) {
      return [german];
    }
    return [german, english];
  }

  static String _translateKnownTerms(String query) {
    var translated = query;
    final phrases = _phrases.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in phrases) {
      final escaped = RegExp.escape(entry.key);
      translated = translated.replaceAll(
        RegExp(
          "(?<![\\p{L}\\p{M}])$escaped(?![\\p{L}\\p{M}])",
          caseSensitive: false,
          unicode: true,
        ),
        entry.value,
      );
    }

    translated = translated.replaceAllMapped(
      RegExp(r"[\p{L}\p{M}]+", unicode: true),
      (match) => _words[match.group(0)!.toLowerCase()] ?? match.group(0)!,
    );
    return translated.replaceAll(RegExp(r"\s+"), " ").trim();
  }
}
