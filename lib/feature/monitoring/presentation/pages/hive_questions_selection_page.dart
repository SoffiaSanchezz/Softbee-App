import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../providers/questions_providers.dart';
import '../providers/hive_questions_selection_controller.dart';
import '../widgets/add_bank_questions_sheet.dart';

/// Pantalla independiente (abierta desde la gestión de colmenas) para
/// configurar las preguntas de UNA colmena. Las preguntas se seleccionan del
/// banco; cada colmena es independiente.
class HiveQuestionsSelectionPage extends ConsumerStatefulWidget {
  final String apiaryId;
  final String hiveId;
  final int hiveNumber;

  const HiveQuestionsSelectionPage({
    super.key,
    required this.apiaryId,
    required this.hiveId,
    required this.hiveNumber,
  });

  @override
  ConsumerState<HiveQuestionsSelectionPage> createState() =>
      _HiveQuestionsSelectionPageState();
}

class _HiveQuestionsSelectionPageState
    extends ConsumerState<HiveQuestionsSelectionPage> {
  static const Color _amarillo = Color(0xFFFBC209);
  static const Color _naranja = Color(0xFFFF9800);
  static const Color _ambarClaro = Color(0xFFFFF8E1);
  static const Color _verde = Color(0xFF4CAF50);
  static const Color _azul = Color(0xFF2196F3);
  static const Color _amarilloOscuro = Color(0xFFF57C00);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(hiveQuestionsSelectionProvider(widget.hiveId).notifier)
          .load(widget.apiaryId, widget.hiveId);
    });
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: GoogleFonts.poppins()),
        backgroundColor: isError ? Colors.red.shade600 : _verde,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(hiveQuestionsSelectionProvider(widget.hiveId));
    final controller =
        ref.read(hiveQuestionsSelectionProvider(widget.hiveId).notifier);

    ref.listen(hiveQuestionsSelectionProvider(widget.hiveId), (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        _snack(next.error!, isError: true);
        controller.clearMessages();
      } else if (next.successMessage != null &&
          next.successMessage != prev?.successMessage) {
        _snack(next.successMessage!);
        controller.clearMessages();
      }
    });

    final assigned = state.assigned;
    final bool busy = state.isProcessing || state.isSyncing;

    return Scaffold(
      backgroundColor: _ambarClaro,
      appBar: AppBar(
        backgroundColor: _amarillo,
        elevation: 0,
        title: Text('Preguntas: Colmena ${widget.hiveNumber}',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            tooltip: 'Recargar',
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: busy
                ? null
                : () => controller.load(widget.apiaryId, widget.hiveId),
          ),
        ],
      ),
      body: state.isLoading
          ? const Center(child: CircularProgressIndicator(color: _naranja))
          : state.selections.isEmpty
              ? _buildBankEmptyState()
              : Column(
                  children: [
                    _buildToolbar(busy, controller),
                    if (busy)
                      const LinearProgressIndicator(
                          minHeight: 2, color: _naranja),
                    Expanded(
                      child: assigned.isEmpty
                          ? _buildNoSelectionState()
                          : ListView(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              children: [
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(4, 4, 4, 8),
                                  child: Text(
                                    'Preguntas de esta colmena (${assigned.length})',
                                    style: GoogleFonts.poppins(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.grey.shade600),
                                  ),
                                ),
                                ...assigned.map(
                                    (s) => _assignedTile(s, controller, busy)),
                              ],
                            ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildToolbar(bool busy, HiveQuestionsSelectionController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: busy
                  ? null
                  : () => showAddBankQuestionsSheet(context,
                      apiaryId: widget.apiaryId, hiveId: widget.hiveId),
              icon: const Icon(Icons.library_add_rounded, size: 18),
              label: Text('Seleccionar del banco',
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600, fontSize: 13)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: _amarilloOscuro,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: busy
                ? null
                : () =>
                    controller.syncFromApiary(widget.apiaryId, widget.hiveId),
            icon: busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.sync, size: 16),
            label: Text('Sincronizar',
                style: GoogleFonts.poppins(
                    fontSize: 12, fontWeight: FontWeight.w600)),
            style: ElevatedButton.styleFrom(
                backgroundColor: _azul,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10))),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Sincronizar y limpiar obsoletas',
            onPressed: busy
                ? null
                : () => controller.reconcile(widget.apiaryId, widget.hiveId),
            icon: const Icon(Icons.cleaning_services_rounded),
            style: IconButton.styleFrom(
                backgroundColor: _naranja.withOpacity(0.12),
                foregroundColor: _naranja),
          ),
        ],
      ),
    );
  }

  Widget _assignedTile(HiveQuestionSelection s,
      HiveQuestionsSelectionController controller, bool busy) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 1,
      color: s.hiveActive ? Colors.green[50] : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: s.hiveActive
                ? _verde.withOpacity(0.3)
                : Colors.grey.withOpacity(0.15)),
      ),
      child: ListTile(
        title: Text(s.pregunta.texto,
            style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: s.hiveActive ? Colors.green[900] : Colors.black87)),
        subtitle: Text(
            '${s.pregunta.categoria ?? "General"} • ${s.pregunta.tipoRespuesta}'
            '${s.hiveActive ? "" : " • inactiva"}',
            style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[600])),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: s.hiveActive,
              activeColor: _verde,
              onChanged: busy ? null : (v) => controller.setHiveActive(s, v),
            ),
            IconButton(
              tooltip: 'Quitar de la colmena',
              icon: const Icon(Icons.remove_circle_outline,
                  color: Colors.redAccent),
              onPressed:
                  busy ? null : () => controller.toggleAssigned(widget.hiveId, s),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 200.ms);
  }

  Widget _buildBankEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inventory_2_outlined,
                size: 64, color: _naranja.withOpacity(0.4)),
            const SizedBox(height: 16),
            Text('El banco del apiario está vacío',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87)),
            const SizedBox(height: 8),
            Text(
                'Agrega preguntas al banco del apiario para poder seleccionarlas en esta colmena.',
                textAlign: TextAlign.center,
                style:
                    GoogleFonts.poppins(fontSize: 13, color: Colors.grey[600])),
          ],
        ),
      ),
    );
  }

  Widget _buildNoSelectionState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.playlist_add_check_circle_outlined,
                size: 64, color: _naranja.withOpacity(0.4)),
            const SizedBox(height: 16),
            Text('No tienes preguntas seleccionadas',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87)),
            const SizedBox(height: 8),
            Text(
                'Revisa el banco de preguntas y selecciona las que quieres utilizar en esta colmena. También puedes traer las generales del apiario con "Sincronizar".',
                textAlign: TextAlign.center,
                style:
                    GoogleFonts.poppins(fontSize: 13, color: Colors.grey[600])),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => showAddBankQuestionsSheet(context,
                  apiaryId: widget.apiaryId, hiveId: widget.hiveId),
              icon: const Icon(Icons.library_add_rounded, size: 18),
              label: Text('Seleccionar del banco',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: _amarilloOscuro,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
            ),
          ],
        ),
      ),
    );
  }
}
