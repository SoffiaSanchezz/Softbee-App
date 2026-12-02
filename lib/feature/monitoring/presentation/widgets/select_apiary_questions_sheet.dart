import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/questions_providers.dart';

const Color _kAmarilloOscuro = Color(0xFFF57C00);
const Color _kNaranja = Color(0xFFFF9800);
const Color _kVerde = Color(0xFF4CAF50);

/// Banco de preguntas como selector para el APIARIO: marca qué preguntas se
/// usan de forma general (is_active del banco). Marcar/desmarcar activa o
/// desactiva la pregunta en el banco; NUNCA la elimina del catálogo.
Future<void> showSelectApiaryQuestionsSheet(
  BuildContext context, {
  required String apiaryId,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _SelectApiaryQuestionsSheet(apiaryId: apiaryId),
  );
}

class _SelectApiaryQuestionsSheet extends ConsumerStatefulWidget {
  final String apiaryId;
  const _SelectApiaryQuestionsSheet({required this.apiaryId});

  @override
  ConsumerState<_SelectApiaryQuestionsSheet> createState() =>
      _SelectApiaryQuestionsSheetState();
}

class _SelectApiaryQuestionsSheetState
    extends ConsumerState<_SelectApiaryQuestionsSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(questionsControllerProvider);
    final controller = ref.read(questionsControllerProvider.notifier);

    final query = _query.trim().toLowerCase();
    final all = state.preguntas.where((p) {
      if (query.isEmpty) return true;
      return p.texto.toLowerCase().contains(query) ||
          (p.categoria ?? '').toLowerCase().contains(query);
    }).toList();
    final selectedCount = state.preguntas.where((p) => p.activa).length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                        color: _kAmarilloOscuro.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10)),
                    child: Icon(Icons.inventory_2_rounded,
                        color: _kAmarilloOscuro, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Banco de preguntas',
                            style: GoogleFonts.poppins(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        Text(
                            'Selecciona las preguntas generales del apiario • $selectedCount activas',
                            style: GoogleFonts.poppins(
                                fontSize: 11.5, color: Colors.grey.shade600)),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('Listo',
                        style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            color: _kAmarilloOscuro)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: GoogleFonts.poppins(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Buscar en el banco...',
                  hintStyle: GoogleFonts.poppins(
                      fontSize: 13, color: Colors.grey.shade400),
                  prefixIcon:
                      Icon(Icons.search_rounded, color: _kAmarilloOscuro),
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey.shade200)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey.shade200)),
                ),
              ),
            ),
            if (state.isLoading)
              const LinearProgressIndicator(minHeight: 2, color: _kNaranja),
            const SizedBox(height: 8),
            Expanded(
              child: all.isEmpty
                  ? Center(
                      child: Text(
                          state.preguntas.isEmpty
                              ? 'El banco del apiario está vacío.'
                              : 'Sin coincidencias.',
                          style:
                              GoogleFonts.poppins(color: Colors.grey.shade600)),
                    )
                  : ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: all.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final p = all[index];
                        return CheckboxListTile(
                          value: p.activa,
                          activeColor: _kVerde,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          title: Text(p.texto,
                              style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: p.activa
                                      ? FontWeight.w600
                                      : FontWeight.w400)),
                          subtitle: Text(
                              '${p.categoria ?? "General"} • ${p.tipoRespuesta}',
                              style: GoogleFonts.poppins(
                                  fontSize: 11, color: Colors.grey.shade500)),
                          onChanged: state.isLoading
                              ? null
                              : (v) => controller
                                  .updatePregunta(p.copyWith(activa: v ?? false)),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
