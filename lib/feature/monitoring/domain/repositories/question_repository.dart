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
  Future<Either<Failure, void>> loadDefaults(String apiaryId);
  Future<Either<Failure, List<Pregunta>>> getTemplates();
  Future<Either<Failure, HiveQuestion>> assignQuestionToHive(
    String hiveId,
    String apiaryQuestionId,
    int order,
  );
  Future<Either<Failure, void>> unassignQuestionFromHive(String hiveQuestionId);

  /// Elimina físicamente la asignación (y sus respuestas de monitoreo).
  Future<Either<Failure, void>> deleteHiveQuestionPermanently(String hiveQuestionId);

  /// Crea en las colmenas del apiario las preguntas activas que les falten.
  /// Si se pasa [questionIds], solo propaga esas preguntas.
  Future<Either<Failure, void>> syncApiaryHives(
    String apiaryId, {
    List<String>? questionIds,
  });
}
