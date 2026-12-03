import 'package:dio/dio.dart';
import '../../domain/entities/question_model.dart';
import '../../domain/entities/hive_question.dart';

abstract class QuestionRemoteDataSource {
  Future<List<Pregunta>> getPreguntas(String apiaryId, String token);
  Future<List<HiveQuestion>> getHiveQuestions(String hiveId, String token);
  Future<Pregunta> createPregunta(Pregunta pregunta, String token);
  Future<Pregunta> updatePregunta(Pregunta pregunta, String token);
  Future<void> deletePregunta(String id, String token);
  Future<void> reorderPreguntas(
    String apiaryId,
    List<String> order,
    String token,
  );
  /// Carga las preguntas predeterminadas que falten. Devuelve cuántas se
  /// agregaron (0 si el apiario ya estaba actualizado).
  Future<int> loadDefaults(String apiaryId, String token);
  Future<List<Pregunta>> getTemplates(String token);
  Future<HiveQuestion> assignQuestionToHive(
    String hiveId,
    String apiaryQuestionId,
    int order,
    String token,
  );
  Future<void> unassignQuestionFromHive(String hiveQuestionId, String token);

  /// Activa/desactiva o reordena una asignación de pregunta en una colmena.
  /// PATCH /api/v1/questions/hive/{id}
  Future<HiveQuestion> updateHiveQuestion(
    String hiveQuestionId, {
    bool? isActive,
    int? displayOrder,
    required String token,
  });

  /// Propaga a todas las colmenas las preguntas activas del apiario que falten.
  /// POST /api/v1/questions/apiary/{id}/sync-hives
  Future<void> syncApiaryHives(
    String apiaryId,
    String token, {
    List<String>? questionIds,
  });

  /// Sincronización add-only idempotente: trae a la colmena las preguntas
  /// ACTIVAS del apiario que falten (sin duplicar ni borrar).
  /// POST /api/v1/questions/hive/{id}/sync-from-apiary
  Future<int> syncHiveFromApiary(String hiveId, String token);

  /// Reconciliación: agrega faltantes y elimina asignaciones cuya pregunta de
  /// apiario quedó inactiva/eliminada.
  /// POST /api/v1/questions/hive/{id}/sync
  Future<List<HiveQuestion>> syncHiveReconcile(String hiveId, String token);
}

class QuestionRemoteDataSourceImpl implements QuestionRemoteDataSource {
  final Dio httpClient;

  QuestionRemoteDataSourceImpl(this.httpClient);

  @override
  Future<List<Pregunta>> getPreguntas(String apiaryId, String token) async {
    try {
      final response = await httpClient.get(
        '/api/v1/questions/apiary/$apiaryId',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final List<dynamic> data = response.data as List<dynamic>;
      return data
          .map<Pregunta>(
            (json) => Pregunta.fromJson(Map<String, dynamic>.from(json)),
          )
          .toList();
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error obteniendo preguntas',
      );
    }
  }

  @override
  Future<List<HiveQuestion>> getHiveQuestions(String hiveId, String token) async {
    try {
      final response = await httpClient.get(
        '/api/v1/questions/hive/$hiveId',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final List<dynamic> data = response.data as List<dynamic>;
      return data
          .map<HiveQuestion>(
            (json) => HiveQuestion.fromJson(Map<String, dynamic>.from(json)),
          )
          .toList();
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error obteniendo preguntas de colmena',
      );
    }
  }

  @override
  Future<List<Pregunta>> getTemplates(String token) async {
    try {
      final response = await httpClient.get(
        '/api/v1/questions/templates',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final List<dynamic> data = response.data as List<dynamic>;

      return data
          .map<Pregunta>(
            (json) => Pregunta.fromJson(Map<String, dynamic>.from(json)),
          )
          .toList();
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error obteniendo banco de preguntas',
      );
    }
  }

  @override
  Future<int> loadDefaults(String apiaryId, String token) async {
    try {
      final response = await httpClient.post(
        '/api/v1/questions/load_defaults/$apiaryId',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final data = response.data;
      if (data is Map && data['added_count'] != null) {
        return (data['added_count'] as num).toInt();
      }
      return 0;
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error cargando banco de preguntas',
      );
    }
  }

  @override
  Future<Pregunta> createPregunta(Pregunta pregunta, String token) async {
    try {
      final response = await httpClient.post(
        '/api/v1/questions',
        data: pregunta.toJson(),
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return Pregunta.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Error creando pregunta');
    }
  }

  @override
  Future<Pregunta> updatePregunta(Pregunta pregunta, String token) async {
    try {
      final response = await httpClient.put(
        '/api/v1/questions/${pregunta.id}',
        data: pregunta.toJson(),
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return Pregunta.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error actualizando pregunta',
      );
    }
  }

  @override
  Future<void> deletePregunta(String id, String token) async {
    try {
      await httpClient.delete(
        '/api/v1/questions/$id',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error eliminando pregunta',
      );
    }
  }

  @override
  Future<void> reorderPreguntas(
    String apiaryId,
    List<String> order,
    String token,
  ) async {
    try {
      await httpClient.put(
        '/api/v1/questions/apiary/$apiaryId/reorder',
        data: {'order': order},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error reordenando preguntas',
      );
    }
  }

  @override
  Future<HiveQuestion> assignQuestionToHive(
    String hiveId,
    String apiaryQuestionId,
    int order,
    String token,
  ) async {
    try {
      // El backend exige display_order >= 1 (Field(..., ge=1)).
      final int safeOrder = order < 1 ? 1 : order;
      final response = await httpClient.post(
        '/api/v1/questions/hive',
        data: {
          'hive_id': hiveId,
          'apiary_question_id': apiaryQuestionId,
          'display_order': safeOrder,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return HiveQuestion.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error asignando pregunta a colmena',
      );
    }
  }

  @override
  Future<void> unassignQuestionFromHive(
    String hiveQuestionId,
    String token,
  ) async {
    try {
      // Desactivación lógica: el registro se conserva para que la sincronización
      // con el apiario no vuelva a crear la asignación.
      await httpClient.patch(
        '/api/v1/questions/hive/$hiveQuestionId',
        data: {'is_active': false},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error desasignando pregunta',
      );
    }
  }

  @override
  Future<HiveQuestion> updateHiveQuestion(
    String hiveQuestionId, {
    bool? isActive,
    int? displayOrder,
    required String token,
  }) async {
    try {
      final Map<String, dynamic> body = {};
      if (isActive != null) body['is_active'] = isActive;
      if (displayOrder != null) {
        body['display_order'] = displayOrder < 1 ? 1 : displayOrder;
      }
      final response = await httpClient.patch(
        '/api/v1/questions/hive/$hiveQuestionId',
        data: body,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return HiveQuestion.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error actualizando pregunta de colmena',
      );
    }
  }

  @override
  Future<void> syncApiaryHives(
    String apiaryId,
    String token, {
    List<String>? questionIds,
  }) async {
    try {
      await httpClient.post(
        '/api/v1/questions/apiary/$apiaryId/sync-hives',
        data: questionIds == null ? null : {'question_ids': questionIds},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ??
            'Error sincronizando colmenas del apiario',
      );
    }
  }

  @override
  Future<int> syncHiveFromApiary(String hiveId, String token) async {
    try {
      final response = await httpClient.post(
        '/api/v1/questions/hive/$hiveId/sync-from-apiary',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final data = response.data;
      if (data is Map && data['total_questions'] != null) {
        return (data['total_questions'] as num).toInt();
      }
      return 0;
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error sincronizando preguntas',
      );
    }
  }

  @override
  Future<List<HiveQuestion>> syncHiveReconcile(
    String hiveId,
    String token,
  ) async {
    try {
      final response = await httpClient.post(
        '/api/v1/questions/hive/$hiveId/sync',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final data = response.data;
      final List<dynamic> list =
          (data is Map && data['questions'] is List) ? data['questions'] : [];
      return list
          .map<HiveQuestion>(
            (json) => HiveQuestion.fromJson(Map<String, dynamic>.from(json)),
          )
          .toList();
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Error sincronizando preguntas',
      );
    }
  }
}
