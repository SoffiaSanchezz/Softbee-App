import 'package:either_dart/either.dart';
import '../../../../core/error/failures.dart';
import '../entities/question_model.dart';
import '../entities/hive_question.dart';

abstract class QuestionRepository {
  Future<Either<Failure, List<Pregunta>>> getPreguntas(String apiaryId);
  Future<Either<Failure, List<HiveQuestion>>> getHiveQuestions(String hiveId);
  Future<Either<Failure, Pregunta>> createPregunta(Pregunta pregunta);
  Future<Either<Failure, Pregunta>> updatePregunta(Pregunta pregunta);
  Future<Either<Failure, void>> deletePregunta(String id, {String? apiaryId});
  Future<Either<Failure, void>> reorderPreguntas(
    String apiaryId,
    List<String> order,
  );
  /// Carga predeterminadas faltantes; devuelve cuántas se agregaron
  /// (0 = el apiario ya estaba actualizado).
  Future<Either<Failure, int>> loadDefaults(String apiaryId);
  Future<Either<Failure, List<Pregunta>>> getTemplates();
  Future<Either<Failure, HiveQuestion>> assignQuestionToHive(
    String hiveId,
    String apiaryQuestionId,
    int order,
  );
  Future<Either<Failure, void>> unassignQuestionFromHive(String hiveQuestionId);

  /// Activa/desactiva o reordena una pregunta ya asignada a una colmena.
  Future<Either<Failure, HiveQuestion>> updateHiveQuestion(
    String hiveQuestionId, {
    bool? isActive,
    int? displayOrder,
  });

  /// Propaga a todas las colmenas las preguntas activas del apiario que falten.
  /// Si se pasa [questionIds], solo propaga esas preguntas.
  Future<Either<Failure, void>> syncApiaryHives(
    String apiaryId, {
    List<String>? questionIds,
  });

  /// Sincroniza (add-only, idempotente) la colmena con las preguntas activas
  /// del apiario. Devuelve el total tras la sincronización.
  Future<Either<Failure, int>> syncHiveFromApiary(String hiveId);

  /// Reconciliación: agrega faltantes y elimina asignaciones obsoletas.
  Future<Either<Failure, List<HiveQuestion>>> syncHiveReconcile(String hiveId);
}
