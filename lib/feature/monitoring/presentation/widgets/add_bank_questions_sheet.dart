import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/questions_providers.dart';

const Color _kAmarilloOscuro = Color(0xFFF57C00);
const Color _kNaranja = Color(0xFFFF9800);
const Color _kVerde = Color(0xFF4CAF50);
const Color _kAzul = Color(0xFF2196F3);

/// Banco de preguntas como selector para UNA colmena: muestra todo el catálogo
/// con un check según esté asignado a esa colmena. Marcar/desmarcar asigna o
/// quita la pregunta de la colmena (no toca el banco ni otras colmenas).
Future<void> showAddBankQuestionsSheet(
  BuildContext context, {
  required String apiaryId,
  required String hiveId,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _AddBankQuestionsSheet(apiaryId: apiaryId, hiveId: hiveId),
  );
}

class _AddBankQuestionsSheet extends ConsumerStatefulWidget {
  final String apiaryId;
  final String hiveId;
  const _AddBankQuestionsSheet({required this.apiaryId, required this.hiveId});

  @override
  ConsumerState<_AddBankQuestionsSheet> createState() =>
      _AddBankQuestionsSheetState();
}

class _AddBankQuestionsSheetState
    extends ConsumerState<_AddBankQuestionsSheet> {
  String _query = '';
  bool _onlyApiaryGeneral = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(hiveQuestionsSelectionProvider(widget.hiveId));
    final controller =
        ref.read(hiveQuestionsSelectionProvider(widget.hiveId).notifier);
    final bool busy = state.isProcessing || state.isSyncing;

    final query = _query.trim().toLowerCase();
    final all = state.selections.where((s) {
      if (_onlyApiaryGeneral && !s.isApiaryGeneral) return false;
      if (query.isEmpty) return true;
      return s.pregunta.texto.toLowerCase().contains(query) ||
          (s.pregunta.categoria ?? '').toLowerCase().contains(query);
    }).toList();
    final selectedCount = state.selections.where((s) => s.isAssigned).length;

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
                            'Selecciona las preguntas de esta colmena • $selectedCount elegidas',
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(
                children: [
                  FilterChip(
                    label: Text('Solo generales del apiario',
                        style: GoogleFonts.poppins(fontSize: 11.5)),
                    selected: _onlyApiaryGeneral,
                    showCheckmark: false,
                    selectedColor: _kAzul.withOpacity(0.15),
                    avatar: Icon(Icons.public,
                        size: 16,
                        color: _onlyApiaryGeneral ? _kAzul : Colors.grey),
                    onSelected: (v) => setState(() => _onlyApiaryGeneral = v),
                  ),
                ],
              ),
            ),
            if (busy) const LinearProgressIndicator(minHeight: 2, color: _kNaranja),
            const SizedBox(height: 8),
            Expanded(
              child: all.isEmpty
                  ? Center(
                      child: Text(
                          state.selections.isEmpty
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
                        final s = all[index];
                        return CheckboxListTile(
                          value: s.isAssigned,
                          activeColor: _kVerde,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          title: Text(s.pregunta.texto,
                              style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: s.isAssigned
                                      ? FontWeight.w600
                                      : FontWeight.w400)),
                          subtitle: Row(
                            children: [
                              Flexible(
                                child: Text(
                                    '${s.pregunta.categoria ?? "General"} • ${s.pregunta.tipoRespuesta}',
                                    style: GoogleFonts.poppins(
                                        fontSize: 11,
                                        color: Colors.grey.shade500)),
                              ),
                              if (s.isApiaryGeneral) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                      color: _kAzul.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(4)),
                                  child: Text('General',
                                      style: GoogleFonts.poppins(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.bold,
                                          color: _kAzul)),
                                ),
                              ],
                            ],
                          ),
                          onChanged: busy
                              ? null
                              : (_) =>
                                  controller.toggleAssigned(widget.hiveId, s),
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
