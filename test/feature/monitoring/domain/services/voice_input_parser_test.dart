import 'package:Softbee/feature/monitoring/domain/services/voice_input_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VoiceInputParser.extractInteger', () {
    test('detecta ocho escrito como palabra', () {
      expect(VoiceInputParser.extractInteger('ocho'), 8);
      expect(VoiceInputParser.extractInteger('colmena número ocho'), 8);
    });

    test('detecta números escritos con dígitos', () {
      expect(VoiceInputParser.extractInteger('selecciona la colmena 8'), 8);
    });

    test('detecta números compuestos y con tilde', () {
      expect(VoiceInputParser.extractInteger('veintiocho'), 28);
      expect(VoiceInputParser.extractInteger('treinta y ocho'), 38);
      expect(VoiceInputParser.extractInteger('dieciséis'), 16);
      expect(VoiceInputParser.extractInteger('ciento ocho'), 108);
    });

    test('detecta ordinales', () {
      expect(VoiceInputParser.extractInteger('la octava colmena'), 8);
    });

    test('no confunde una palabra que contiene uno', () {
      expect(VoiceInputParser.extractInteger('ninguno'), isNull);
    });
  });

  group('VoiceInputParser.matchOption', () {
    const diseaseOptions = ['Varroa', 'Loque'];

    test('conserva la opción canónica sin distinguir tildes o mayúsculas', () {
      expect(VoiceInputParser.matchOption('VARROA', diseaseOptions), 'Varroa');
    });

    test('corrige barroa y variantes como Varroa', () {
      expect(VoiceInputParser.matchOption('barroa', diseaseOptions), 'Varroa');
      expect(
        VoiceInputParser.matchOption('creo que hay baroa', diseaseOptions),
        'Varroa',
      );
    });

    test('corrige bloque o lo que como Loque', () {
      expect(VoiceInputParser.matchOption('bloque', diseaseOptions), 'Loque');
      expect(
        VoiceInputParser.matchOption('parece lo que', diseaseOptions),
        'Loque',
      );
    });

    test('acepta una variación fonética cercana', () {
      expect(
        VoiceInputParser.matchOption('barroa europea', ['Varroa europea']),
        'Varroa europea',
      );
    });

    test('rechaza una respuesta sin relación con las opciones', () {
      expect(
        VoiceInputParser.matchOption('abejas sanas', diseaseOptions),
        isNull,
      );
    });
  });

  group('VoiceInputParser.containsAnyPhrase', () {
    test('normaliza sí con tilde', () {
      expect(
        VoiceInputParser.containsAnyPhrase('Sí, otra colmena', ['si']),
        isTrue,
      );
    });

    test('compara palabras completas', () {
      expect(VoiceInputParser.containsAnyPhrase('siguiente', ['si']), isFalse);
    });
  });
}
