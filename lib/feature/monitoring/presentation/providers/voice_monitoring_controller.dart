import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:permission_handler/permission_handler.dart';
import 'voice_monitoring_state.dart';
import '../../domain/entities/hive_question.dart';
import '../../domain/repositories/question_repository.dart';
import '../../domain/repositories/answer_repository.dart';
import '../../../beehive/domain/repositories/beehive_repository.dart';
import '../../../beehive/domain/entities/beehive.dart';
import '../../../../core/services/offline_storage_service.dart';
import '../../../../core/services/offline_storage_provider.dart';
import 'questions_providers.dart';
import '../../../beehive/presentation/providers/beehive_providers.dart';
import '../../../maya/domain/repositories/maya_repository.dart';
import '../../../maya/presentation/providers/maya_providers.dart';
import '../../domain/entities/question_model.dart';
import '../../domain/services/voice_input_parser.dart';

final voiceMonitoringControllerProvider =
    StateNotifierProvider.autoDispose<VoiceMonitoringController, VoiceMonitoringState>((ref) {
  final questionRepo = ref.read(questionRepositoryProvider);
  final answerRepo = ref.read(answerRepositoryProvider);
  final beehiveRepo = ref.read(beehiveRepositoryProvider);
  final mayaRepo = ref.read(mayaRepositoryProvider);
  final offlineStorage = ref.read(offlineStorageServiceProvider);
  return VoiceMonitoringController(
    questionRepo: questionRepo,
    answerRepo: answerRepo,
    beehiveRepo: beehiveRepo,
    mayaRepo: mayaRepo,
    offlineStorage: offlineStorage,
  );
});

class VoiceMonitoringController extends StateNotifier<VoiceMonitoringState> {
  final QuestionRepository questionRepo;
  final AnswerRepository answerRepo;
  final BeehiveRepository beehiveRepo;
  final MayaRepository mayaRepo;
  final OfflineStorageService offlineStorage;

  late stt.SpeechToText _speech;
  late FlutterTts _flutterTts;
  late AudioPlayer _audioPlayer;
  bool _speechInitialized = false;
  String _speechLocaleId = 'es-CO';
  bool _isSpeaking = false;
  bool _isMonitoringActive = false;
  bool _isDisposed = false;
  Timer? _ttsFallbackTimer;
  Timer? _listeningTimer;

  static const int _silenceTimeoutSeconds = 7;

  VoiceMonitoringController({
    required this.questionRepo,
    required this.answerRepo,
    required this.beehiveRepo,
    required this.mayaRepo,
    required this.offlineStorage,
  }) : super(const VoiceMonitoringState()) {
    _speech = stt.SpeechToText();
    _audioPlayer = AudioPlayer();
    _initTts();
  }

  void _initTts() {
    _flutterTts = FlutterTts();
    _flutterTts.setLanguage("es-ES");
    _flutterTts.setPitch(1.1);
    _flutterTts.setSpeechRate(0.5);
    _flutterTts.awaitSpeakCompletion(false);
    
    _flutterTts.setCompletionHandler(() {
      if (_isDisposed || !_isMonitoringActive || !_isSpeaking) return;
      _isSpeaking = false;
      _handleStepTransition();
    });

    _flutterTts.setErrorHandler((msg) {
      if (_isDisposed || !_isMonitoringActive || !_isSpeaking) return;
      _isSpeaking = false;
      _handleStepTransition();
    });
  }

  void _handleStepTransition() {
    if (_isDisposed || !_isMonitoringActive) return;
    _ttsFallbackTimer?.cancel();
    _listeningTimer?.cancel();

    Future.delayed(const Duration(milliseconds: 500), () {
      if (_isDisposed || !_isMonitoringActive) return;

      switch (state.step) {
        case MonitoringStep.greeting:
          _askForHive();
          break;
        case MonitoringStep.selectHive:
        case MonitoringStep.askingQuestions:
        case MonitoringStep.askContinuation:
          _playBeepAndListen();
          break;
        case MonitoringStep.error:
          // Opcionalmente, reintentar o preguntar algo
          break;
        default:
          break;
      }
    });
  }

  Future<void> _playBeepAndListen() async {
    if (_isDisposed || !_isMonitoringActive) return;

    try {
      // En Web, la ruta a veces requiere el prefijo 'assets/' explícito dependiendo de audioplayers
      await _audioPlayer.play(AssetSource('audio/beep.mp3'));
    } catch (e) {
      debugPrint("Maya Flow: Audio error (ignoring): $e");
    }
    if (_isDisposed || !_isMonitoringActive) return;
    startListening();
  }

  Future<void> initMonitoring(String apiaryId) async {
    if (_isDisposed) return;
    _isMonitoringActive = true;

    // Solicitar permiso de micrófono antes de iniciar el flujo de voz
    if (!kIsWeb) {
      var micStatus = await Permission.microphone.status;
      if (_isDisposed || !_isMonitoringActive) return;
      if (micStatus.isDenied) {
        micStatus = await Permission.microphone.request();
        if (_isDisposed || !_isMonitoringActive) return;
      }
      if (!micStatus.isGranted) {
        state = state.copyWith(
          step: MonitoringStep.error,
          errorMessage: 'Se necesita permiso de micrófono para usar Maya Voz.',
        );
        return;
      }
    }

    state = state.copyWith(
      step: MonitoringStep.initial,
      availableHives: const [],
      selectedHive: null,
      questions: const [],
      currentQuestionIndex: 0,
      answers: const {},
      lastRecognizedWords: '',
      errorMessage: null,
      isOffline: false,
    );
    
    final hivesResult = await beehiveRepo.getBeehivesByApiary(apiaryId);
    if (_isDisposed || !_isMonitoringActive) return;
    hivesResult.fold(
      (failure) {
        state = state.copyWith(step: MonitoringStep.error, errorMessage: failure.message);
        _speak("Hubo un error al cargar tus colmenas. Por favor revisa tu conexión.");
      },
      (hives) {
        state = state.copyWith(availableHives: hives);
        if (hives.isEmpty) {
          _speak("No tienes colmenas en este apiario. Crea una primero.");
          state = state.copyWith(step: MonitoringStep.finished);
        } else {
          // Precargar en segundo plano las preguntas de todas las colmenas
          // para que Maya pueda hacer el trazado completo si luego se pierde
          // la señal. Best-effort: no bloquea el saludo.
          _precacheHiveQuestions(hives);
          _startGreeting();
        }
      },
    );
  }

  /// Precarga (best-effort) las preguntas de monitoreo de cada colmena mientras
  /// haya conexión, para que estén disponibles offline durante la revisión.
  void _precacheHiveQuestions(List<Beehive> hives) {
    for (final hive in hives) {
      if (hive.id.isEmpty || hive.id.startsWith('temp_')) continue;
      unawaited(mayaRepo.precacheHiveMonitoring(hive.id));
    }
  }

  void _startGreeting() {
    state = state.copyWith(step: MonitoringStep.greeting);
    _speak("Hola apicultor. Soy Maya. ¿Con qué colmena quieres iniciar?");
  }

  void _askForHive() {
    state = state.copyWith(step: MonitoringStep.selectHive);
    _speak("Dime el número de la colmena.");
  }

  Future<void> _speak(String text) async {
    if (_isDisposed || !_isMonitoringActive) return;
    if (text.trim().isEmpty) {
      _isSpeaking = false;
      _handleStepTransition();
      return;
    }
    debugPrint("Maya dice: $text");
    _isSpeaking = true;
    
    if (_speech.isListening) await _speech.stop();
    if (_isDisposed || !_isMonitoringActive) return;
    state = state.copyWith(isListening: false);

    _ttsFallbackTimer?.cancel();
    _ttsFallbackTimer = Timer(Duration(milliseconds: (text.length * 100).clamp(3500, 15000)), () {
      if (_isSpeaking && !_isDisposed && _isMonitoringActive) {
        _isSpeaking = false;
        _handleStepTransition();
      }
    });

    try {
      unawaited(_flutterTts.speak(text).catchError((e) {
        if (_isDisposed || !_isMonitoringActive) return;
        _isSpeaking = false;
        _handleStepTransition();
      }));
    } catch (e) {
      if (_isDisposed || !_isMonitoringActive) return;
      _isSpeaking = false;
      _handleStepTransition();
    }
  }

  Future<void> startListening() async {
    if (state.isListening ||
        _isSpeaking ||
        _isDisposed ||
        !_isMonitoringActive) {
      return;
    }

    if (!_speechInitialized) {
      _speechInitialized = await _speech.initialize(
        onStatus: (val) {
          if (val == 'notListening' || val == 'done') {
            _listeningTimer?.cancel();
            if (!_isDisposed && _isMonitoringActive) {
              state = state.copyWith(isListening: false);
            }
          }
        },
        onError: (val) {
          _listeningTimer?.cancel();
          if (!_isDisposed && _isMonitoringActive) {
            state = state.copyWith(isListening: false);
          }
        },
      );

      if (_speechInitialized) {
        _speechLocaleId = await _resolveSpeechLocale();
        debugPrint('Maya Voz: reconocimiento configurado en $_speechLocaleId');
      }
    }

    if (_isDisposed || !_isMonitoringActive) return;
    if (_speechInitialized) {
      state = state.copyWith(isListening: true, lastRecognizedWords: '');

      _listeningTimer?.cancel();
      _listeningTimer = Timer(
        const Duration(seconds: _silenceTimeoutSeconds),
        () {
          if (_isDisposed || !_isMonitoringActive) return;
          if (state.isListening && state.lastRecognizedWords.trim().isEmpty) {
            _handleNoAudio();
          }
        },
      );

      await _speech.listen(
        onResult: (val) {
          if (_isDisposed || !_isMonitoringActive) return;

          final recognizedWords = val.finalResult
              ? _selectBestTranscript(
                  val.alternates.map((alternate) => alternate.recognizedWords),
                )
              : val.recognizedWords;
          state = state.copyWith(lastRecognizedWords: recognizedWords);

          if (val.finalResult) {
            _listeningTimer?.cancel();
            stopListening();
            _processInput(recognizedWords);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: _speechLocaleId,
          listenFor: const Duration(seconds: 8),
          pauseFor: const Duration(seconds: 2),
          partialResults: true,
          cancelOnError: true,
          onDevice: false,
          listenMode: stt.ListenMode.confirmation,
        ),
      );
    }
  }

  Future<String> _resolveSpeechLocale() async {
    try {
      final systemLocale = await _speech.systemLocale();
      if (systemLocale != null && _isSpanishLocale(systemLocale.localeId)) {
        return systemLocale.localeId;
      }

      final locales = await _speech.locales();
      const preferredLocales = [
        'es-co',
        'es-419',
        'es-mx',
        'es-us',
        'es-es',
      ];

      for (final preferred in preferredLocales) {
        for (final locale in locales) {
          if (_normalizeLocaleId(locale.localeId) == preferred) {
            return locale.localeId;
          }
        }
      }

      for (final locale in locales) {
        if (_isSpanishLocale(locale.localeId)) return locale.localeId;
      }
    } catch (error) {
      debugPrint(
        'Maya Voz: no se pudo consultar el idioma del dispositivo: $error',
      );
    }

    // La aplicación usa español de Colombia. El reconocedor puede admitirlo
    // en línea aunque no aparezca entre los idiomas instalados localmente.
    return 'es-CO';
  }

  bool _isSpanishLocale(String localeId) {
    final normalized = _normalizeLocaleId(localeId);
    return normalized == 'es' || normalized.startsWith('es-');
  }

  String _normalizeLocaleId(String localeId) {
    return localeId.toLowerCase().replaceAll('_', '-');
  }

  String _selectBestTranscript(Iterable<String> alternatives) {
    final candidates = alternatives
        .map((alternative) => alternative.trim())
        .where((alternative) => alternative.isNotEmpty)
        .toSet()
        .toList();
    if (candidates.isEmpty) return '';

    return candidates.firstWhere(
      _matchesExpectedInput,
      orElse: () => candidates.first,
    );
  }

  bool _matchesExpectedInput(String input) {
    if (state.step == MonitoringStep.selectHive) {
      final number = _extractNumber(input);
      return number != null &&
          state.availableHives.any((hive) => hive.beehiveNumber == number);
    }

    if (state.step == MonitoringStep.askingQuestions &&
        state.currentQuestionIndex < state.questions.length) {
      final question =
          state.questions[state.currentQuestionIndex].apiaryQuestion;
      if (question == null) return false;

      final options = question.opciones
              ?.map((option) => option.trim())
              .where((option) => option.isNotEmpty)
              .toList() ??
          const <String>[];

      if (_isOptionsType(question.tipoRespuesta) && options.isNotEmpty) {
        final number = _extractNumber(input);
        final isValidIndex =
            number != null && number > 0 && number <= options.length;
        return isValidIndex ||
            VoiceInputParser.matchOption(input, options) != null;
      }

      if (_isNumberType(question.tipoRespuesta)) {
        final number = _extractNumber(input);
        if (number == null) return false;
        final minOk = question.min == null || number >= question.min!;
        final maxOk = question.max == null || number <= question.max!;
        return minOk && maxOk;
      }

      if (_isBooleanType(question.tipoRespuesta)) {
        return VoiceInputParser.matchOption(input, const ['si', 'no']) != null;
      }
    }

    if (state.step == MonitoringStep.askContinuation) {
      return VoiceInputParser.containsAnyPhrase(input, const [
        'si',
        'no',
        'otra',
        'continuar',
        'vale',
        'terminar',
        'finalizar',
        'fin',
      ]);
    }

    return true;
  }

  void _handleNoAudio() {
    if (_isDisposed || !_isMonitoringActive) return;
    stopListening();
    _speak("No logré escucharte, intenta nuevamente.");
  }

  void _processInput(String input) {
    final cleaned = input.trim();
    if (cleaned.isEmpty) {
      _handleNoAudio();
      return;
    }
    debugPrint("Usuario dijo: $cleaned");

    if (state.step == MonitoringStep.selectHive) {
      _handleHiveSelection(cleaned);
    } else if (state.step == MonitoringStep.askingQuestions) {
      _handleAnswer(cleaned);
    } else if (state.step == MonitoringStep.askContinuation) {
      _handleContinuation(cleaned);
    }
  }

  void _handleHiveSelection(String input) {
    final number = _extractNumber(input);
    if (number != null) {
      final hive = state.availableHives.firstWhere(
        (h) => h.beehiveNumber == number,
        orElse: () => const Beehive(id: '', apiaryId: ''),
      );

      if (hive.id.isNotEmpty) {
        state = state.copyWith(selectedHive: hive, step: MonitoringStep.loadingQuestions);
        _speak("Colmena $number seleccionada. Cargando preguntas.");
        _loadHiveQuestions(hive.id);
      } else {
        _speak("No encontré la colmena $number. Por favor repítela.");
      }
    } else {
      _speak("No entendí. Dime el número de la colmena.");
    }
  }

  void _loadHiveQuestions(String hiveId) async {
    final result = await mayaRepo.iniciarMonitoreoVoz(hiveId);
    if (_isDisposed || !_isMonitoringActive) return;
    result.fold(
      (failure) {
        if (!_isDisposed) {
          // Limpiar el mensaje de error para los logs
          final cleanError = failure.message.replaceAll('Exception:', '').trim();
          debugPrint("Maya Voz Error Backend: $cleanError");
          
          state = state.copyWith(
            step: MonitoringStep.error, 
            errorMessage: "Error al obtener preguntas"
          );

          // Sin conexión y sin preguntas precargadas para esta colmena: se
          // avisa que deben cargarse con señal antes de ir al campo.
          _speak(
            "No pude obtener las preguntas de esta colmena. Si estás sin conexión, "
            "abre esta colmena con internet al menos una vez para descargarlas. "
            "¿Deseas monitorear otra colmena?",
          );
          
          state = state.copyWith(step: MonitoringStep.askContinuation);
        }
      },
      (data) {
        // Diagnóstico: ver la forma real de la respuesta para detectar
        // desajustes de claves entre backend y cliente.
        debugPrint("Maya Voz: claves de la respuesta -> ${data.keys.toList()}");

        final pList = _extractQuestionList(data);
        debugPrint("Maya Voz: elementos de pregunta encontrados -> ${pList.length}");

        final questions = pList.map((raw) {
          final p = Map<String, dynamic>.from(raw as Map);

          final String texto = _firstNonEmpty([
            p['texto'],
            p['question_text'],
            p['question'],
            p['pregunta'],
            p['text'],
            p['title'],
          ]);
          if (texto.isEmpty) return null;

          final opciones = _extractOptions(p);
          final String tipo = _firstNonEmpty([
            p['tipo'],
            p['question_type'],
            p['type'],
            p['tipo_respuesta'],
          ], fallback: 'texto');

          final id = (p['id'] ??
                  p['hive_question_id'] ??
                  p['apiary_question_id'] ??
                  p['question_id'] ??
                  '')
              .toString();

          return HiveQuestion(
            id: id,
            hiveId: hiveId,
            apiaryQuestionId: (p['apiary_question_id'] ?? '').toString(),
            displayOrder: _asInt(p['display_order'] ?? p['orden'] ?? p['order']) ?? 0,
            isActive: true,
            apiaryQuestion: Pregunta(
              id: id,
              apiarioId: '',
              texto: texto,
              tipoRespuesta: tipo,
              obligatoria: (p['obligatoria'] ?? p['is_required'] ?? false) == true,
              orden: 0,
              opciones: opciones,
              min: _asInt(p['min'] ?? p['min_value']),
              max: _asInt(p['max'] ?? p['max_value']),
            ),
          );
        }).whereType<HiveQuestion>().toList();

        debugPrint("Maya Voz: Preguntas recibidas de la DB: ${questions.length}");
        for(var q in questions) {
          debugPrint(" - [${q.apiaryQuestion?.tipoRespuesta}] ${q.apiaryQuestion?.texto}");
        }

        if (questions.isEmpty) {
          debugPrint("Maya Voz: La lista de preguntas está vacía.");
          _speak("No hay preguntas activas para esta colmena en la base de datos. ¿Deseas monitorear otra?");
          state = state.copyWith(step: MonitoringStep.askContinuation);
        } else {
          state = state.copyWith(
            questions: questions,
            currentQuestionIndex: 0,
            step: MonitoringStep.askingQuestions,
            answers: {},
          );
          _askCurrentQuestion();
        }
      },
    );
  }

  void _askCurrentQuestion() {
    final index = state.currentQuestionIndex;
    if (index >= state.questions.length) {
      _finishMonitoring();
      return;
    }

    final question = state.questions[index].apiaryQuestion!;
    var speechText = question.texto.trim();

    if (_isOptionsType(question.tipoRespuesta)) {
      final optionsText = _formatOptionsForSpeech(question.opciones ?? []);
      if (optionsText.isNotEmpty) {
        speechText += '. Las opciones son: $optionsText.';
      }
    } else if (_isBooleanType(question.tipoRespuesta)) {
      speechText += '. Las opciones son sí o no.';
    } else if (_isNumberType(question.tipoRespuesta)) {
      speechText += '. Por favor, dime un número.';
      if (question.min != null && question.max != null) {
        speechText += ' Entre ${question.min} y ${question.max}.';
      }
    }

    _speak(speechText);
  }

  bool _isOptionsType(String type) {
    final normalized = VoiceInputParser.normalize(type);
    return const {
      'opciones',
      'seleccion',
      'select',
      'selection',
    }.contains(normalized);
  }

  bool _isNumberType(String type) {
    final normalized = VoiceInputParser.normalize(type);
    return const {
      'numero',
      'cantidad',
      'number',
      'numeric',
    }.contains(normalized);
  }

  bool _isBooleanType(String type) {
    final normalized = VoiceInputParser.normalize(type);
    return const {
      'bool',
      'boolean',
      'booleano',
      'si no',
      'yes no',
    }.contains(normalized);
  }

  void _handleAnswer(String input) {
    if (state.currentQuestionIndex >= state.questions.length) return;

    final question = state.questions[state.currentQuestionIndex];
    final configuredQuestion = question.apiaryQuestion!;
    var processed = input;
    var valid = true;

    final options = configuredQuestion.opciones
            ?.map((option) => option.trim())
            .where((option) => option.isNotEmpty)
            .toList() ??
        const <String>[];

    if (_isOptionsType(configuredQuestion.tipoRespuesta) &&
        options.isNotEmpty) {
      final number = _extractNumber(input);
      if (number != null && number > 0 && number <= options.length) {
        processed = options[number - 1];
      } else {
        final match = VoiceInputParser.matchOption(input, options);
        if (match != null) {
          processed = match;
        } else {
          valid = false;
        }
      }
    } else if (_isNumberType(configuredQuestion.tipoRespuesta)) {
      final number = _extractNumber(input);
      final minOk = configuredQuestion.min == null ||
          (number != null && number >= configuredQuestion.min!);
      final maxOk = configuredQuestion.max == null ||
          (number != null && number <= configuredQuestion.max!);
      if (number != null && minOk && maxOk) {
        processed = number.toString();
      } else {
        valid = false;
      }
    } else if (_isBooleanType(configuredQuestion.tipoRespuesta)) {
      final match = VoiceInputParser.matchOption(input, const ['si', 'no']);
      if (match != null) {
        processed = match;
      } else {
        valid = false;
      }
    }

    if (!valid) {
      _speak('Respuesta no válida, por favor repítela.');
      return;
    }

    final updatedAnswers = Map<String, String>.from(state.answers)
      ..[question.id] = processed;
    state = state.copyWith(
      answers: updatedAnswers,
      currentQuestionIndex: state.currentQuestionIndex + 1,
      // Mostrar la respuesta corregida y guardar siempre la opción canónica.
      lastRecognizedWords: processed,
    );

    _askCurrentQuestion();
  }

  void _finishMonitoring() {
    _saveAllAnswers();
  }

  void _handleContinuation(String input) {
    final yesOrNo =
        VoiceInputParser.matchOption(input, const ['si', 'no']);
    final wantsToFinish =
        yesOrNo == 'no' ||
        VoiceInputParser.containsAnyPhrase(input, const [
          'terminar',
          'terminemos',
          'finalizar',
          'finalizamos',
          'finalicemos',
          'fin',
        ]);

    if (wantsToFinish) {
      _speak('Entendido. Monitoreo finalizado.');
      state = state.copyWith(step: MonitoringStep.finished);
      return;
    }

    final wantsToContinue =
        yesOrNo == 'si' ||
        VoiceInputParser.containsAnyPhrase(input, const [
          'otra',
          'continuar',
          'vale',
        ]);
    if (wantsToContinue) {
      state = state.copyWith(
        selectedHive: null,
        questions: const [],
        currentQuestionIndex: 0,
        answers: const {},
        lastRecognizedWords: '',
        step: MonitoringStep.selectHive,
      );
      _askForHive();
    } else {
      _speak('No te entendí. ¿Deseas monitorear otra colmena?');
    }
  }

  Future<void> _saveAllAnswers() async {
    final selectedHive = state.selectedHive;
    if (_isDisposed || selectedHive == null) return;
    final answers = Map<String, String>.from(state.answers);

    state = state.copyWith(step: MonitoringStep.saving);
    await _speak("Guardando respuestas.");

    // Mapeo correcto para el backend: el backend usa BatchAnswerItemSchema
    // que requiere: hive_question_id, answer, score (opcional)
    final respuestas = answers.entries.map((e) {
      final hiveQuestionId = e.key;
      final valorStr = e.value.toString();
      
      // Intentar calcular un score básico si es bool
      int score = 0;
      final normalizedValue = VoiceInputParser.normalize(valorStr);
      if (normalizedValue == 'si' || normalizedValue == 'true') {
        score = 10;
      }

      return {
        'hive_question_id': hiveQuestionId,
        'answer': valorStr,
        'score': score,
      };
    }).toList();

    final result = await mayaRepo.guardarRespuestasVoz(selectedHive.id, respuestas);
    result.fold(
      (failure) async {
        debugPrint("Maya Voz Error al guardar: ${failure.message}");
        await offlineStorage.saveAnswersLocally({
          'hive_id': selectedHive.id,
          'answers': respuestas, // Usamos nombres estándar
          'timestamp': DateTime.now().toIso8601String(),
        });
        if (!_isDisposed) {
          state = state.copyWith(isOffline: true, hasOfflineData: true, step: MonitoringStep.askContinuation);
          await _speak("Hubo un problema al conectar con el servidor. Guardé los datos localmente. ¿Deseas monitorear otra colmena?");
        }
      },
      (success) async {
        if (!_isDisposed) {
          state = state.copyWith(step: MonitoringStep.askContinuation);
          await _speak("Monitoreo guardado exitosamente. ¿Deseas monitorear otra colmena?");
        }
      },
    );
  }

  Future<void> syncOfflineData() async {
    try {
      final offlineData = await offlineStorage.getOfflineAnswers();
      if (offlineData.isEmpty) {
        if (!_isDisposed) state = state.copyWith(hasOfflineData: false);
        return;
      }
      if (!_isDisposed) state = state.copyWith(hasOfflineData: true);

      bool allSynced = true;
      for (final data in offlineData) {
        final hiveId = data['hive_id']?.toString();
        // La clave guardada por _saveAllAnswers es 'answers' (con fallback a 'respuestas')
        final rawList = data['answers'] ?? data['respuestas'];
        if (hiveId == null || rawList == null) {
          debugPrint("Maya Voz Sync: registro offline inválido, se omite: $data");
          continue;
        }

        final List<Map<String, dynamic>> respuestas =
            List<Map<String, dynamic>>.from(rawList);

        final result = await mayaRepo.guardarRespuestasVoz(hiveId, respuestas);
        result.fold(
          (failure) {
            allSynced = false;
            debugPrint("Maya Voz Sync: falló el envío de respuestas: ${failure.message}");
          },
          (_) {
            debugPrint("Maya Voz Sync: respuestas de colmena $hiveId enviadas.");
          },
        );

        // Si una falla, detenemos para reintentar en la próxima oportunidad
        if (!allSynced) break;
      }

      // Solo limpiamos la cola si TODO se sincronizó correctamente
      if (allSynced) {
        await offlineStorage.clearOfflineAnswers();
        if (!_isDisposed) state = state.copyWith(hasOfflineData: false, isOffline: false);
        debugPrint("Maya Voz Sync: sincronización completa, cola vaciada.");
      } else {
        if (!_isDisposed) state = state.copyWith(hasOfflineData: true);
      }
    } catch (e) {
      debugPrint("Maya Voz Sync: error inesperado: $e");
      if (!_isDisposed) state = state.copyWith(hasOfflineData: true);
    }
  }

  String _formatOptionsForSpeech(List<String> options) {
    final cleaned = options.map((o) => o.trim()).where((o) => o.isNotEmpty).toList();
    if (cleaned.isEmpty) return '';
    if (cleaned.length == 1) return cleaned.first;
    if (cleaned.length == 2) return "${cleaned[0]} o ${cleaned[1]}";
    final allButLast = cleaned.sublist(0, cleaned.length - 1).join(", ");
    return "$allButLast o ${cleaned.last}";
  }

  /// Encuentra la lista de preguntas dentro de la respuesta, tolerando las
  /// distintas claves que puede usar el backend (o el cache).
  List<dynamic> _extractQuestionList(Map<String, dynamic> data) {
    const candidateKeys = [
      'preguntas',
      'questions',
      'hive_questions',
      'items',
      'data',
      'results',
    ];

    for (final key in candidateKeys) {
      final value = data[key];
      if (value is List) return value;
      // A veces la lista viene anidada dentro de un objeto (ej. data.preguntas)
      if (value is Map) {
        for (final innerKey in candidateKeys) {
          if (value[innerKey] is List) return value[innerKey] as List;
        }
      }
    }

    // Último recurso: si algún valor de primer nivel es una lista de objetos
    // que parecen preguntas, la usamos.
    for (final value in data.values) {
      if (value is List &&
          value.isNotEmpty &&
          value.first is Map &&
          (value.first as Map).keys.any((k) => k.toString().contains('question') ||
              k.toString().contains('texto') ||
              k.toString().contains('pregunta'))) {
        return value;
      }
    }

    return const [];
  }

  /// Extrae opciones de una pregunta, aceptando List o String separado por
  /// comas, y filtrando valores vacíos o basura.
  List<String>? _extractOptions(Map<String, dynamic> p) {
    final raw = p['opciones'] ?? p['options'] ?? p['choices'];
    if (raw == null) return null;

    List<String> list;
    if (raw is List) {
      list = raw.map((o) => o.toString()).toList();
    } else if (raw is String) {
      list = raw.split(',');
    } else {
      return null;
    }

    final cleaned = list
        .map((o) => o.trim())
        .where((o) => o.isNotEmpty && o != '{}')
        .toList();
    return cleaned.isEmpty ? null : cleaned;
  }

  String _firstNonEmpty(List<dynamic> values, {String fallback = ''}) {
    for (final v in values) {
      if (v != null) {
        final s = v.toString().trim();
        if (s.isNotEmpty) return s;
      }
    }
    return fallback;
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  int? _extractNumber(String text) {
    return VoiceInputParser.extractInteger(text);
  }

  /// Detiene la voz, el micrófono y los temporizadores al cerrar la vista.
  Future<void> stopMonitoring() async {
    if (_isDisposed) return;

    _isMonitoringActive = false;
    _isSpeaking = false;
    _ttsFallbackTimer?.cancel();
    _listeningTimer?.cancel();
    state = state.copyWith(isListening: false);

    try {
      await Future.wait<dynamic>([
        _flutterTts.stop(),
        _speech.cancel(),
        _audioPlayer.stop(),
      ]);
    } catch (e) {
      debugPrint("Maya Flow: error al detener audio y micrófono: $e");
    }
  }

  void stopListening() {
    _listeningTimer?.cancel();
    _speech.stop();
    if (!_isDisposed && _isMonitoringActive) state = state.copyWith(isListening: false);
  }

  @override
  void dispose() {
    _isMonitoringActive = false;
    _isSpeaking = false;
    _isDisposed = true;
    _ttsFallbackTimer?.cancel();
    _listeningTimer?.cancel();
    _flutterTts.stop();
    _speech.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }
}
