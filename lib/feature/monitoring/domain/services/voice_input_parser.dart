/// Interpreta transcripciones de voz en español para el flujo de monitoreo.
///
/// El reconocedor del sistema puede devolver variantes fonéticamente cercanas.
/// Este parser conserva las respuestas canónicas configuradas en cada pregunta.
class VoiceInputParser {
  const VoiceInputParser._();

  static const Map<String, int> _smallNumbers = {
    'cero': 0,
    'un': 1,
    'uno': 1,
    'una': 1,
    'dos': 2,
    'tres': 3,
    'cuatro': 4,
    'cinco': 5,
    'seis': 6,
    'siete': 7,
    'ocho': 8,
    'nueve': 9,
    'diez': 10,
    'once': 11,
    'doce': 12,
    'trece': 13,
    'catorce': 14,
    'quince': 15,
    'dieciseis': 16,
    'diecisiete': 17,
    'dieciocho': 18,
    'diecinueve': 19,
    'veinte': 20,
    'veintiun': 21,
    'veintiuno': 21,
    'veintiuna': 21,
    'veintidos': 22,
    'veintitres': 23,
    'veinticuatro': 24,
    'veinticinco': 25,
    'veintiseis': 26,
    'veintisiete': 27,
    'veintiocho': 28,
    'veintinueve': 29,
  };

  static const Map<String, int> _tens = {
    'treinta': 30,
    'cuarenta': 40,
    'cincuenta': 50,
    'sesenta': 60,
    'setenta': 70,
    'ochenta': 80,
    'noventa': 90,
  };

  static const Map<String, int> _hundreds = {
    'cien': 100,
    'ciento': 100,
    'doscientos': 200,
    'doscientas': 200,
    'trescientos': 300,
    'trescientas': 300,
    'cuatrocientos': 400,
    'cuatrocientas': 400,
    'quinientos': 500,
    'quinientas': 500,
    'seiscientos': 600,
    'seiscientas': 600,
    'setecientos': 700,
    'setecientas': 700,
    'ochocientos': 800,
    'ochocientas': 800,
    'novecientos': 900,
    'novecientas': 900,
  };

  static const Map<String, int> _ordinals = {
    'primer': 1,
    'primero': 1,
    'primera': 1,
    'segundo': 2,
    'segunda': 2,
    'tercero': 3,
    'tercera': 3,
    'cuarto': 4,
    'cuarta': 4,
    'quinto': 5,
    'quinta': 5,
    'sexto': 6,
    'sexta': 6,
    'septimo': 7,
    'septima': 7,
    'octavo': 8,
    'octava': 8,
    'noveno': 9,
    'novena': 9,
    'decimo': 10,
    'decima': 10,
  };

  /// Errores frecuentes del reconocimiento para términos apícolas.
  /// Solo se aplican si la respuesta corregida existe entre las opciones.
  static const Map<String, String> _recognitionCorrections = {
    'barroa': 'varroa',
    'baroa': 'varroa',
    'varoa': 'varroa',
    'bloque': 'loque',
    'lo que': 'loque',
  };

  /// Pasa el texto a minúsculas, elimina tildes y normaliza separadores.
  static String normalize(String text) {
    const replacements = {
      'á': 'a',
      'à': 'a',
      'ä': 'a',
      'â': 'a',
      'é': 'e',
      'è': 'e',
      'ë': 'e',
      'ê': 'e',
      'í': 'i',
      'ì': 'i',
      'ï': 'i',
      'î': 'i',
      'ó': 'o',
      'ò': 'o',
      'ö': 'o',
      'ô': 'o',
      'ú': 'u',
      'ù': 'u',
      'ü': 'u',
      'û': 'u',
      'ñ': 'n',
    };

    final buffer = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final character = String.fromCharCode(rune);
      buffer.write(replacements[character] ?? character);
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Extrae el primer número entero pronunciado o escrito en la frase.
  /// Admite dígitos, cardinales hasta 999 y ordinales del primero al décimo.
  static int? extractInteger(String text) {
    final digitMatch = RegExp(r'\d+').firstMatch(text);
    if (digitMatch != null) {
      return int.tryParse(digitMatch.group(0)!);
    }

    final normalized = normalize(text);
    if (normalized.isEmpty) return null;

    final words = normalized.split(' ');
    for (var index = 0; index < words.length; index++) {
      final value = _parseNumberAt(words, index);
      if (value != null) {
        final isNegative = index > 0 && words[index - 1] == 'menos';
        return isNegative ? -value : value;
      }
    }
    return null;
  }

  /// Devuelve la opción canónica que mejor corresponde a la transcripción.
  /// Retorna `null` cuando no hay coincidencia suficientemente clara.
  static String? matchOption(String input, List<String> options) {
    final normalizedInput = normalize(input);
    if (normalizedInput.isEmpty) return null;

    final candidates = options
        .map((option) => _OptionCandidate(option.trim(), normalize(option)))
        .where(
          (option) =>
              option.original.isNotEmpty && option.normalized.isNotEmpty,
        )
        .toList();
    if (candidates.isEmpty) return null;

    final directMatch = _findDirectMatch(normalizedInput, candidates);
    if (directMatch != null) return directMatch.original;

    final correctedInput = _applyRecognitionCorrections(normalizedInput);
    if (correctedInput != normalizedInput) {
      final correctedMatch = _findDirectMatch(correctedInput, candidates);
      if (correctedMatch != null) return correctedMatch.original;
    }

    final scored =
        candidates
            .map(
              (option) => _ScoredOption(
                option,
                _bestSimilarity({
                  normalizedInput,
                  correctedInput,
                }, option.normalized),
              ),
            )
            .toList()
          ..sort((left, right) => right.score.compareTo(left.score));

    final best = scored.first;
    final bestThreshold = _minimumSimilarity(best.option.normalized);
    if (best.score < bestThreshold) return null;

    if (scored.length > 1) {
      final second = scored[1];
      final secondThreshold = _minimumSimilarity(second.option.normalized);
      final bothArePlausible = second.score >= secondThreshold;
      if (bothArePlausible && best.score - second.score < 0.08) {
        return null;
      }
    }

    return best.option.original;
  }

  /// Indica si el texto contiene alguna palabra o frase completa.
  static bool containsAnyPhrase(String input, Iterable<String> phrases) {
    final normalizedInput = normalize(input);
    if (normalizedInput.isEmpty) return false;

    return phrases.any((phrase) {
      final normalizedPhrase = normalize(phrase);
      return normalizedPhrase.isNotEmpty &&
          _containsPhrase(normalizedInput, normalizedPhrase);
    });
  }

  static int? _parseNumberAt(List<String> words, int index) {
    final word = words[index];

    final ordinal = _ordinals[word];
    if (ordinal != null) return ordinal;

    final hundred = _hundreds[word];
    if (hundred != null) {
      if (index + 1 < words.length) {
        final remainder = _parseUnderHundred(words, index + 1);
        if (remainder != null) return hundred + remainder;
      }
      return hundred;
    }

    return _parseUnderHundred(words, index);
  }

  static int? _parseUnderHundred(List<String> words, int index) {
    if (index >= words.length) return null;

    final word = words[index];
    final small = _smallNumbers[word];
    if (small != null) {
      // Algunos reconocedores separan "veinti ocho".
      if (word == 'veinte' &&
          index + 2 < words.length &&
          words[index + 1] == 'y') {
        final unit = _unitValue(words[index + 2]);
        if (unit != null) return small + unit;
      }
      if (word == 'diez' &&
          index + 2 < words.length &&
          words[index + 1] == 'y') {
        final unit = _unitValue(words[index + 2]);
        if (unit != null) return small + unit;
      }
      return small;
    }

    if (word == 'veinti' && index + 1 < words.length) {
      final unit = _unitValue(words[index + 1]);
      if (unit != null) return 20 + unit;
    }

    final ten = _tens[word];
    if (ten == null) return null;

    if (index + 2 < words.length && words[index + 1] == 'y') {
      final unit = _unitValue(words[index + 2]);
      if (unit != null) return ten + unit;
    }
    return ten;
  }

  static int? _unitValue(String word) {
    final value = _smallNumbers[word];
    return value != null && value >= 1 && value <= 9 ? value : null;
  }

  static _OptionCandidate? _findDirectMatch(
    String normalizedInput,
    List<_OptionCandidate> options,
  ) {
    for (final option in options) {
      if (normalizedInput == option.normalized) return option;
    }

    final matches =
        options
            .where(
              (option) => _containsPhrase(normalizedInput, option.normalized),
            )
            .toList()
          ..sort(
            (left, right) =>
                right.normalized.length.compareTo(left.normalized.length),
          );
    return matches.isEmpty ? null : matches.first;
  }

  static String _applyRecognitionCorrections(String input) {
    var corrected = ' $input ';
    for (final entry in _recognitionCorrections.entries) {
      corrected = corrected.replaceAll(' ${entry.key} ', ' ${entry.value} ');
    }
    return corrected.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static bool _containsPhrase(String input, String phrase) {
    return ' $input '.contains(' $phrase ');
  }

  static double _bestSimilarity(Set<String> inputs, String option) {
    var best = 0.0;
    final optionWordCount = option.split(' ').length;

    for (final input in inputs) {
      final words = input.split(' ');
      final phrases = <String>{input};
      final minimumLength = optionWordCount > 1 ? optionWordCount - 1 : 1;
      final maximumLength = optionWordCount + 1;

      for (var length = minimumLength; length <= maximumLength; length++) {
        if (length > words.length) continue;
        for (var start = 0; start + length <= words.length; start++) {
          phrases.add(words.sublist(start, start + length).join(' '));
        }
      }

      for (final phrase in phrases) {
        final score = _similarity(phrase, option);
        if (score > best) best = score;
      }
    }
    return best;
  }

  static double _similarity(String left, String right) {
    final compactLeft = left.replaceAll(' ', '');
    final compactRight = right.replaceAll(' ', '');
    if (compactLeft == compactRight) return 1.0;

    final normalScore = _levenshteinSimilarity(compactLeft, compactRight);
    final phoneticScore = _levenshteinSimilarity(
      _spanishPhoneticKey(compactLeft),
      _spanishPhoneticKey(compactRight),
    );
    return normalScore > phoneticScore ? normalScore : phoneticScore;
  }

  static String _spanishPhoneticKey(String value) {
    return value.replaceAll('v', 'b').replaceAll('h', '');
  }

  static double _levenshteinSimilarity(String left, String right) {
    final longestLength = left.length > right.length
        ? left.length
        : right.length;
    if (longestLength == 0) return 1.0;
    return 1 - (_levenshteinDistance(left, right) / longestLength);
  }

  static int _levenshteinDistance(String left, String right) {
    if (left.isEmpty) return right.length;
    if (right.isEmpty) return left.length;

    var previous = List<int>.generate(right.length + 1, (index) => index);
    for (var leftIndex = 0; leftIndex < left.length; leftIndex++) {
      final current = List<int>.filled(right.length + 1, 0);
      current[0] = leftIndex + 1;

      for (var rightIndex = 0; rightIndex < right.length; rightIndex++) {
        final substitutionCost =
            left.codeUnitAt(leftIndex) == right.codeUnitAt(rightIndex) ? 0 : 1;
        final insertion = current[rightIndex] + 1;
        final deletion = previous[rightIndex + 1] + 1;
        final substitution = previous[rightIndex] + substitutionCost;
        current[rightIndex + 1] = _minimum(insertion, deletion, substitution);
      }
      previous = current;
    }
    return previous.last;
  }

  static int _minimum(int first, int second, int third) {
    var result = first < second ? first : second;
    if (third < result) result = third;
    return result;
  }

  static double _minimumSimilarity(String option) {
    final length = option.replaceAll(' ', '').length;
    if (length <= 3) return 0.90;
    if (length == 4) return 0.75;
    return 0.78;
  }
}

class _OptionCandidate {
  final String original;
  final String normalized;

  const _OptionCandidate(this.original, this.normalized);
}

class _ScoredOption {
  final _OptionCandidate option;
  final double score;

  const _ScoredOption(this.option, this.score);
}
