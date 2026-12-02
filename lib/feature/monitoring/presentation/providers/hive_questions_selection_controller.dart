import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/entities/question_model.dart';
import '../../domain/entities/hive_question.dart';
import '../../domain/repositories/question_repository.dart';

/// Relación entre una pregunta del banco y su asignación REAL a una colmena.
///
/// `isAssigned` refleja la existencia de una fila HiveQuestion en el servidor
/// (lo que el usuario asignó), NO el estado `activa` del banco. Así, el banco
/// y las preguntas de la colmena quedan completamente separados.
class HiveQuestionSelection {
  final Pregunta pregunta;
  final bool isAssigned;
  final String? hiveQuestionId;
  final bool hiveActive;
  final int hiveOrder;

  /// `true` si la pregunta está activa como general del apiario (is_active del
  /// banco). Sirve solo como REFERENCIA visual al configurar la colmena.
  final bool isApiaryGeneral;

  HiveQuestionSelection({
    required this.pregunta,
    required this.isAssigned,
    this.hiveQuestionId,
    this.hiveActive = false,
    this.hiveOrder = 0,
    this.isApiaryGeneral = false,
  });

  HiveQuestionSelection copyWith({
    Pregunta? pregunta,
    bool? isAssigned,
    String? hiveQuestionId,
    bool? hiveActive,
    int? hiveOrder,
    bool? isApiaryGeneral,
    bool clearHiveQuestionId = false,
  }) {
    return HiveQuestionSelection(
      pregunta: pregunta ?? this.pregunta,
      isAssigned: isAssigned ?? this.isAssigned,
      hiveQuestionId:
          clearHiveQuestionId ? null : (hiveQuestionId ?? this.hiveQuestionId),
      hiveActive: hiveActive ?? this.hiveActive,
      hiveOrder: hiveOrder ?? this.hiveOrder,
      isApiaryGeneral: isApiaryGeneral ?? this.isApiaryGeneral,
    );
  }
}

class HiveQuestionsSelectionState {
  final List<HiveQuestionSelection> selections;
  final bool isLoading;
  final bool isProcessing;
  final bool isSyncing;
  final String? error;
  final String? successMessage;

  HiveQuestionsSelectionState({
    this.selections = const [],
    this.isLoading = false,
    this.isProcessing = false,
    this.isSyncing = false,
    this.error,
    this.successMessage,
  });

  /// Preguntas efectivamente asignadas a la colmena, ordenadas.
  List<HiveQuestionSelection> get assigned {
    final list = selections.where((s) => s.isAssigned).toList();
    list.sort((a, b) => a.hiveOrder.compareTo(b.hiveOrder));
    return list;
  }

  /// Preguntas del banco que todavía no están asignadas a la colmena.
  List<HiveQuestionSelection> get available =>
      selections.where((s) => !s.isAssigned).toList();

  HiveQuestionsSelectionState copyWith({
    List<HiveQuestionSelection>? selections,
    bool? isLoading,
    bool? isProcessing,
    bool? isSyncing,
    String? error,
    String? successMessage,
  }) {
    return HiveQuestionsSelectionState(
      selections: selections ?? this.selections,
      isLoading: isLoading ?? this.isLoading,
      isProcessing: isProcessing ?? this.isProcessing,
      isSyncing: isSyncing ?? this.isSyncing,
      error: error,
      successMessage: successMessage,
    );
  }
}

class HiveQuestionsSelectionController
    extends StateNotifier<HiveQuestionsSelectionState> {
  final QuestionRepository _repository;
  bool _mounted = true;

  HiveQuestionsSelectionController(this._repository)
      : super(HiveQuestionsSelectionState());

  @override
  void dispose() {
    _mounted = false;
    super.dispose();
  }

  Future<void> load(String apiaryId, String hiveId) async {
    state = state.copyWith(isLoading: true, error: null, successMessage: null);

    final results = await Future.wait([
      _repository.getPreguntas(apiaryId),
      _repository.getHiveQuestions(hiveId),
    ]);

    if (!_mounted) return;

    final bankResult = results[0];
    final assignedResult = results[1];

    if (bankResult.isLeft) {
      state = state.copyWith(isLoading: false, error: bankResult.left.message);
      return;
    }
    if (assignedResult.isLeft) {
      state =
          state.copyWith(isLoading: false, error: assignedResult.left.message);
      return;
    }

    final bank = bankResult.right as List<Pregunta>;
    final assigned = assignedResult.right as List<HiveQuestion>;

    final selections = bank.map((p) {
      final matches = assigned.where((a) => a.apiaryQuestionId == p.id);
      final hq = matches.isNotEmpty ? matches.first : null;
      return HiveQuestionSelection(
        pregunta: p,
        isAssigned: hq != null,
        hiveQuestionId: hq?.id,
        hiveActive: hq?.isActive ?? false,
        hiveOrder: hq?.displayOrder ?? 0,
        isApiaryGeneral: p.activa, // referencia: activa como general del apiario
      );
    }).toList();

    if (_mounted) {
      state = state.copyWith(isLoading: false, selections: selections);
    }
  }

  int get _nextOrder {
    final orders =
        state.selections.where((s) => s.isAssigned).map((s) => s.hiveOrder);
    final maxOrder = orders.isEmpty ? 0 : orders.reduce((a, b) => a > b ? a : b);
    return maxOrder < 1 ? 1 : maxOrder + 1;
  }

  Future<void> toggleAssigned(
    String hiveId,
    HiveQuestionSelection selection,
  ) async {
    state = state.copyWith(isProcessing: true, error: null, successMessage: null);

    if (selection.isAssigned) {
      if (selection.hiveQuestionId == null) {
        state = state.copyWith(isProcessing: false);
        return;
      }
      final result =
          await _repository.unassignQuestionFromHive(selection.hiveQuestionId!);
      if (!_mounted) return;
      result.fold(
        (f) => state = state.copyWith(isProcessing: false, error: f.message),
        (_) {
          _replace(selection.pregunta.id, (s) => s.copyWith(
                isAssigned: false,
                hiveActive: false,
                hiveOrder: 0,
                clearHiveQuestionId: true,
              ));
          state = state.copyWith(
            isProcessing: false,
            successMessage: 'Pregunta quitada de la colmena',
          );
        },
      );
    } else {
      final order = selection.pregunta.orden >= 1
          ? selection.pregunta.orden
          : _nextOrder;
      final result = await _repository.assignQuestionToHive(
        hiveId,
        selection.pregunta.id,
        order,
      );
      if (!_mounted) return;
      result.fold(
        (f) => state = state.copyWith(isProcessing: false, error: f.message),
        (hq) {
          _replace(selection.pregunta.id, (s) => s.copyWith(
                isAssigned: true,
                hiveQuestionId: hq.id,
                hiveActive: hq.isActive,
                hiveOrder: hq.displayOrder,
              ));
          state = state.copyWith(
            isProcessing: false,
            successMessage: 'Pregunta añadida a la colmena',
          );
        },
      );
    }
  }

  Future<void> setHiveActive(
    HiveQuestionSelection selection,
    bool active,
  ) async {
    if (selection.hiveQuestionId == null) return;
    state = state.copyWith(isProcessing: true, error: null, successMessage: null);

    final result = await _repository.updateHiveQuestion(
      selection.hiveQuestionId!,
      isActive: active,
    );
    if (!_mounted) return;
    result.fold(
      (f) => state = state.copyWith(isProcessing: false, error: f.message),
      (hq) {
        _replace(selection.pregunta.id,
            (s) => s.copyWith(hiveActive: hq.isActive));
        state = state.copyWith(isProcessing: false);
      },
    );
  }

  /// Sincronización segura (add-only, idempotente) con las preguntas generales
  /// (activas) del apiario: recupera las que falten sin duplicar ni borrar.
  Future<void> syncFromApiary(String apiaryId, String hiveId) async {
    state = state.copyWith(isSyncing: true, error: null, successMessage: null);
    final result = await _repository.syncHiveFromApiary(hiveId);
    if (!_mounted) return;
    await result.fold(
      (f) async => state = state.copyWith(isSyncing: false, error: f.message),
      (total) async {
        await load(apiaryId, hiveId);
        if (_mounted) {
          state = state.copyWith(
            isSyncing: false,
            successMessage: 'Sincronización completada ($total preguntas)',
          );
        }
      },
    );
  }

  /// Reconciliación: agrega faltantes y elimina asignaciones obsoletas.
  Future<void> reconcile(String apiaryId, String hiveId) async {
    state = state.copyWith(isSyncing: true, error: null, successMessage: null);
    final result = await _repository.syncHiveReconcile(hiveId);
    if (!_mounted) return;
    await result.fold(
      (f) async => state = state.copyWith(isSyncing: false, error: f.message),
      (_) async {
        await load(apiaryId, hiveId);
        if (_mounted) {
          state = state.copyWith(
            isSyncing: false,
            successMessage: 'Colmena reconciliada con el apiario',
          );
        }
      },
    );
  }

  void _replace(
    String preguntaId,
    HiveQuestionSelection Function(HiveQuestionSelection) update,
  ) {
    if (!_mounted) return;
    final newList = state.selections
        .map((s) => s.pregunta.id == preguntaId ? update(s) : s)
        .toList();
    state = state.copyWith(selections: newList);
  }

  void clearMessages() {
    state = state.copyWith(error: null, successMessage: null);
  }
}
