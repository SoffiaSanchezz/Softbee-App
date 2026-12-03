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
    if (state.isListening || _isSpeaking || _isDisposed || !_isMonitoringActive) return;

    if (!_speechInitialized) {
      _speechInitialized = await _speech.initialize(
        onStatus: (val) {
          if (val == 'notListening' || val == 'done') {
            _listeningTimer?.cancel();
            if (!_isDisposed && _isMonitoringActive) state = state.copyWith(isListening: false);
          }
        },
        onError: (val) {
          _listeningTimer?.cancel();
          if (!_isDisposed && _isMonitoringActive) state = state.copyWith(isListening: false);
        },
      );
    }

    if (_isDisposed || !_isMonitoringActive) return;
    if (_speechInitialized) {
      state = state.copyWith(isListening: true, lastRecognizedWords: "");

      _listeningTimer?.cancel();
      _listeningTimer = Timer(const Duration(seconds: _silenceTimeoutSeconds), () {
        if (_isDisposed || !_isMonitoringActive) return;
        if (state.isListening && state.lastRecognizedWords.trim().isEmpty) {
          _handleNoAudio();
        }
      });

      await _speech.listen(
        onResult: (val) {
          if (!_isDisposed && _isMonitoringActive) {
            state = state.copyWith(lastRecognizedWords: val.recognizedWords);
            if (val.finalResult) {
              _listeningTimer?.cancel();
              stopListening();
              _processInput(val.recognizedWords);
            }
          }
        },
        localeId: "es-ES",
        listenFor: const Duration(seconds: 5),
      );
    }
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
      _handleHiveSelection(cleaned.toLowerCase());
    } else if (state.step == MonitoringStep.askingQuestions) {
      _handleAnswer(cleaned.toLowerCase());
    } else if (state.step == MonitoringStep.askContinuation) {
      _handleContinuation(cleaned.toLowerCase());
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
    int index = state.currentQuestionIndex;
    if (index >= state.questions.length) {
      _finishMonitoring();
      return;
    }

    final q = state.questions[index].apiaryQuestion!;
    String textoVoz = q.texto.trim();

    // Lógica mejorada para leer opciones según el tipo de respuesta
    if (q.tipoRespuesta.toLowerCase() == 'opciones' || q.tipoRespuesta.toLowerCase() == 'seleccion') {
      final opcionesTexto = _formatOptionsForSpeech(q.opciones ?? []);
      if (opcionesTexto.isNotEmpty) {
        textoVoz += ". Las opciones son: $opcionesTexto.";
      }
    } else if (q.tipoRespuesta.toLowerCase() == 'bool' || q.tipoRespuesta.toLowerCase() == 'si_no') {
      textoVoz += ". Las opciones son sí o no.";
    } else if (q.tipoRespuesta.toLowerCase() == 'numero' || q.tipoRespuesta.toLowerCase() == 'cantidad') {
      textoVoz += ". Por favor, dime un número.";
      if (q.min != null && q.max != null) {
        textoVoz += " Entre ${q.min} y ${q.max}.";
      }
    }

    _speak(textoVoz);
  }

  void _handleAnswer(String input) {
    if (state.currentQuestionIndex >= state.questions.length) return;
    
    final question = state.questions[state.currentQuestionIndex];
    final q = question.apiaryQuestion!;
    String processed = input;
    bool valid = true;

    final opciones = q.opciones?.map((o) => o.trim()).where((o) => o.isNotEmpty).toList() ?? [];
    final tipo = q.tipoRespuesta.toLowerCase();
    final esOpciones =
        tipo == 'opciones' || tipo == 'seleccion' || tipo == 'selección';
    final esNumero = tipo == 'numero' || tipo == 'cantidad';

    if (esOpciones && opciones.isNotEmpty) {
      final numero = _extractNumber(input);
      if (numero != null && numero > 0 && numero <= opciones.length) {
        processed = opciones[numero - 1];
      } else {
        final match = opciones.firstWhere(
          (o) => input.toLowerCase().contains(o.toLowerCase()),
          orElse: () => "",
        );
        if (match.isNotEmpty) {
          processed = match;
        } else {
          valid = false;
        }
      }
    } else if (esNumero) {
      final numero = _extractNumber(input);
      final minOk = q.min == null || (numero != null && numero >= q.min!);
      final maxOk = q.max == null || (numero != null && numero <= q.max!);
      if (numero != null && minOk && maxOk) {
        processed = numero.toString();
      } else {
        valid = false;
      }
    }

    if (!valid) {
      _speak("Respuesta no válida, por favor repítela.");
      return;
    }

    final updatedAnswers = Map<String, String>.from(state.answers)..[question.id] = processed;
    state = state.copyWith(
      answers: updatedAnswers,
      currentQuestionIndex: state.currentQuestionIndex + 1,
    );
    
    _askCurrentQuestion();
  }

  void _finishMonitoring() {
    _saveAllAnswers();
  }

  void _handleContinuation(String input) {
    final lower = input.toLowerCase();
    if (lower.contains("si") || lower.contains("otra") || lower.contains("continuar") || lower.contains("vale")) {
      state = state.copyWith(
        selectedHive: null,
        questions: const [],
        currentQuestionIndex: 0,
        answers: const {},
        lastRecognizedWords: '',
        step: MonitoringStep.selectHive,
      );
      _askForHive();
    } else if (lower.contains("no") || lower.contains("terminar") || lower.contains("fin")) {
      _speak("Entendido. Monitoreo finalizado.");
      state = state.copyWith(step: MonitoringStep.finished);
    } else {
      _speak("No te entendí. ¿Deseas monitorear otra colmena?");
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
      if (valorStr.toLowerCase() == 'si' || valorStr.toLowerCase() == 'true') {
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
    final Map<String, int> words = {
      'uno': 1, 'una': 1, 'primero': 1, 'primera': 1,
      'dos': 2, 'segundo': 2, 'segunda': 2,
      'tres': 3, 'tercero': 3, 'tercera': 3,
      'cuatro': 4, 'cinco': 5, 'diez': 10
    };
    final match = RegExp(r'\d+').firstMatch(text);
    if (match != null) return int.tryParse(match.group(0)!);
    for (var entry in words.entries) {
      if (text.contains(entry.key)) return entry.value;
    }
    return null;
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
