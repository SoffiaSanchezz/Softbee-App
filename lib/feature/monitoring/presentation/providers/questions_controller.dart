import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/entities/question_model.dart';
import '../../domain/repositories/question_repository.dart';
import 'questions_providers.dart';

class QuestionsController extends StateNotifier<QuestionsState> {
  final QuestionRepository _repository;

  QuestionsController(this._repository) : super(QuestionsState());

  Future<void> fetchPreguntas(String apiaryId) async {
    state = state.copyWith(isLoading: true, error: null);
    final result = await _repository.getPreguntas(apiaryId);
    result.fold(
      (failure) =>
          state = state.copyWith(isLoading: false, error: failure.message),
      (preguntas) =>
          state = state.copyWith(isLoading: false, preguntas: preguntas),
    );
  }

  Future<bool> createPregunta(Pregunta pregunta) async {
    final result = await _repository.createPregunta(pregunta);
    if (result.isLeft) {
      state = state.copyWith(error: result.left.message);
      return false;
    }
    // Propaga SOLO la nueva pregunta a las colmenas (no bloquea si falla).
    // Offline el id es temporal y no se puede propagar todavía.
    final created = result.right;
    if (!created.id.startsWith('temp_')) {
      await _repository.syncApiaryHives(pregunta.apiarioId, questionIds: [created.id]);
    }
    await fetchPreguntas(pregunta.apiarioId);
    return true;
  }

  Future<void> updatePregunta(Pregunta pregunta) async {
    final result = await _repository.updatePregunta(pregunta);
    result.fold(
      (failure) => state = state.copyWith(error: failure.message),
      (_) => fetchPreguntas(pregunta.apiarioId),
    );
  }

  Future<void> deletePregunta(String id, String apiaryId) async {
    final result = await _repository.deletePregunta(id, apiaryId: apiaryId);
    result.fold(
      (failure) => state = state.copyWith(error: failure.message),
      (_) => fetchPreguntas(apiaryId),
    );
  }

  Future<void> reorderPreguntas(String apiaryId, List<String> order) async {
    final result = await _repository.reorderPreguntas(apiaryId, order);
    result.fold(
      (failure) => state = state.copyWith(error: failure.message),
      (_) => fetchPreguntas(apiaryId),
    );
  }

  /// Carga las preguntas predeterminadas faltantes.
  ///
  /// Devuelve el número de preguntas agregadas (0 = el apiario ya estaba
  /// actualizado) o `null` si ocurrió un error. En éxito refresca la lista.
  Future<int?> loadDefaults(String apiaryId) async {
    state = state.copyWith(isLoading: true, error: null);
    final result = await _repository.loadDefaults(apiaryId);
    return await result.fold(
      (failure) async {
        state = state.copyWith(isLoading: false, error: failure.message);
        return null;
      },
      (addedCount) async {
        // Refresca el banco tras la carga (también deja isLoading en false).
        await fetchPreguntas(apiaryId);
        return addedCount;
      },
    );
  }

  Future<void> fetchTemplates() async {
    final result = await _repository.getTemplates();
    result.fold((failure) {
      // No sobrescribimos el error principal para no bloquear la vista del apiario
      print('Error cargando plantillas: ${failure.message}');
    }, (templates) => state = state.copyWith(templates: templates));
  }
}
