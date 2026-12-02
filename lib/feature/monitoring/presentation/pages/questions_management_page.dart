import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:Softbee/feature/apiaries/presentation/providers/apiary_providers.dart';
import 'package:Softbee/feature/apiaries/domain/entities/apiary.dart';
import 'package:Softbee/feature/beehive/presentation/providers/beehive_providers.dart';
import 'package:Softbee/feature/beehive/presentation/controllers/beehive_controller.dart';
import '../../domain/entities/question_model.dart';
import '../providers/questions_providers.dart';
import '../providers/hive_questions_selection_controller.dart';
import '../widgets/monitoring_widgets.dart';
import '../widgets/add_bank_questions_sheet.dart';
import '../widgets/select_apiary_questions_sheet.dart';

// Paleta Softbee
const Color _kAmarillo = Color(0xFFFBC209);
const Color _kNaranja = Color(0xFFFF9800);
const Color _kAmbarClaro = Color(0xFFFFF8E1);
const Color _kVerde = Color(0xFF4CAF50);
const Color _kAzul = Color(0xFF2196F3);
const Color _kAmarilloOscuro = Color(0xFFF57C00);

class QuestionsManagementScreen extends ConsumerStatefulWidget {
  final String apiaryId;
  const QuestionsManagementScreen({super.key, required this.apiaryId});

  @override
  ConsumerState<QuestionsManagementScreen> createState() =>
      _QuestionsManagementScreenState();
}

class _QuestionsManagementScreenState
    extends ConsumerState<QuestionsManagementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  String? _selectedHiveId;
  String _categoryFilter = 'Todas';

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(apiariesControllerProvider.notifier).fetchApiaries();
      ref
          .read(beehiveControllerProvider.notifier)
          .fetchBeehivesByApiary(widget.apiaryId);
      ref
          .read(questionsControllerProvider.notifier)
          .fetchPreguntas(widget.apiaryId);
      ref.read(questionsControllerProvider.notifier).fetchTemplates();
    });
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  void _refresh() {
    ref
        .read(questionsControllerProvider.notifier)
        .fetchPreguntas(widget.apiaryId);
    if (_selectedHiveId != null) {
      ref
          .read(hiveQuestionsSelectionProvider(_selectedHiveId!).notifier)
          .load(widget.apiaryId, _selectedHiveId!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final questionsState = ref.watch(questionsControllerProvider);

    ref.listen(questionsControllerProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        _showSnack(next.error!, isError: true);
      }
    });

    return Scaffold(
      backgroundColor: _kAmbarClaro,
      appBar: AppBar(
        backgroundColor: _kAmarillo,
        elevation: 0,
        title: Text('Gestión de Preguntas',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600, color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'Recargar',
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _refresh,
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle:
              GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 12),
          tabs: const [
            Tab(icon: Icon(Icons.inventory_2_rounded, size: 20), text: 'Banco'),
            Tab(icon: Icon(Icons.location_on_rounded, size: 20), text: 'Apiario'),
            Tab(icon: Icon(Icons.hive_rounded, size: 20), text: 'Colmena'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _buildBankTab(questionsState),
          _buildApiaryGeneralTab(questionsState),
          _buildHiveTab(),
        ],
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _tab,
        builder: (context, _) {
          if (_tab.index != 0) return const SizedBox.shrink();
          return FloatingActionButton.extended(
            heroTag: 'new',
            onPressed: () => _showPreguntaDialog(),
            backgroundColor: _kVerde,
            icon: const Icon(Icons.add, color: Colors.white),
            label: Text('Nueva Pregunta',
                style: GoogleFonts.poppins(
                    color: Colors.white, fontWeight: FontWeight.w600)),
          ).animate().scale(delay: 200.ms);
        },
      ),
    );
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins()),
        backgroundColor: isError ? Colors.red.shade600 : _kVerde,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _buildErrorState(String message, VoidCallback onRetry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_rounded, size: 64, color: Colors.red.shade200),
            const SizedBox(height: 16),
            Text('No se pudieron cargar las preguntas',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87)),
            const SizedBox(height: 8),
            Text(
                'Revisa tu conexión con el backend. El banco de preguntas no se eliminó; solo no se pudo obtener del servidor.',
                textAlign: TextAlign.center,
                style:
                    GoogleFonts.poppins(fontSize: 13, color: Colors.grey[600])),
            const SizedBox(height: 6),
            Text(message,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style:
                    GoogleFonts.poppins(fontSize: 11, color: Colors.grey[400])),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text('Reintentar',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: _kAmarilloOscuro,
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

  // ===========================================================================
  // TAB 1 — BANCO (catálogo de preguntas predeterminadas / personalizadas)
  // ===========================================================================

  Widget _buildBankTab(QuestionsState state) {
    if (state.isLoading && state.preguntas.isEmpty) {
      return const LoadingWidget(message: 'Cargando banco de preguntas...');
    }
    final apiariesState = ref.watch(apiariesControllerProvider);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          children: [
            _buildBankHeader(apiariesState.allApiaries, state),
            _buildBankToolbar(state),
            Expanded(
              child: (state.error != null && state.preguntas.isEmpty)
                  ? _buildErrorState(
                      state.error!,
                      () => ref
                          .read(questionsControllerProvider.notifier)
                          .fetchPreguntas(widget.apiaryId))
                  : state.preguntas.isEmpty
                      ? EmptyStateWidget(
                          icon: Icons.quiz_outlined,
                          title: 'Banco vacío',
                          subtitle:
                              'Crea una pregunta o importa las preguntas predeterminadas del sistema.',
                          actionText: 'Preguntas predeterminadas',
                          onAction: _showQuestionBankDialog,
                          color: _kNaranja)
                      : _buildBankList(state.preguntas),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBankHeader(List<Apiary> apiarios, QuestionsState state) {
    final currentApiary = apiarios.firstWhere((a) => a.id == widget.apiaryId,
        orElse: () => Apiary(id: '', name: 'Apiario', userId: ''));
    final activas = state.preguntas.where((p) => p.activa).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        children: [
          EnhancedCardWidget(
            title: 'Banco de preguntas (catálogo)',
            subtitle: currentApiary.name,
            icon: Icons.inventory_2_rounded,
            color: _kNaranja,
            trailing: Text('${state.preguntas.length} preguntas',
                style: GoogleFonts.poppins(
                    fontWeight: FontWeight.bold, color: _kNaranja, fontSize: 12)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                  child: StatCardWidget(
                      label: 'En el banco',
                      value: '${state.preguntas.length}',
                      icon: Icons.quiz,
                      color: _kAmarilloOscuro)),
              const SizedBox(width: 8),
              Expanded(
                  child: StatCardWidget(
                      label: 'Generales (apiario)',
                      value: '$activas',
                      icon: Icons.public,
                      color: _kAzul)),
              const SizedBox(width: 8),
              Expanded(
                  child: StatCardWidget(
                      label: 'Plantillas',
                      value: '${state.templates.length}',
                      icon: Icons.library_books,
                      color: _kVerde,
                      onTap: _showQuestionBankDialog)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBankToolbar(QuestionsState state) {
    final categories = <String>{
      'Todas',
      ...state.preguntas.map((p) => p.categoria ?? 'General'),
    }.toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kAmarillo.withOpacity(0.3)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: categories.contains(_categoryFilter)
                      ? _categoryFilter
                      : 'Todas',
                  isExpanded: true,
                  icon: Icon(Icons.filter_list_rounded, color: _kAmarilloOscuro),
                  style:
                      GoogleFonts.poppins(fontSize: 13, color: Colors.black87),
                  items: categories
                      .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text(
                              c == 'Todas' ? 'Todas las categorías' : c)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _categoryFilter = v ?? 'Todas'),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Preguntas predeterminadas',
            onPressed: _showQuestionBankDialog,
            icon: const Icon(Icons.library_books_rounded),
            style: IconButton.styleFrom(
                backgroundColor: _kAmarilloOscuro.withOpacity(0.12),
                foregroundColor: _kAmarilloOscuro),
          ),
        ],
      ),
    );
  }

  Widget _buildBankList(List<Pregunta> preguntas) {
    final filtered = _categoryFilter == 'Todas'
        ? preguntas
        : preguntas
            .where((p) => (p.categoria ?? 'General') == _categoryFilter)
            .toList();

    if (filtered.isEmpty) {
      return Center(
        child: Text('No hay preguntas en esta categoría.',
            style: GoogleFonts.poppins(color: Colors.grey.shade600)),
      );
    }

    final Map<String, List<Pregunta>> grouped = {};
    for (final p in filtered) {
      grouped.putIfAbsent(p.categoria ?? 'Sin Categoría', () => []).add(p);
    }
    final sortedCats = grouped.keys.toList()..sort();

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      itemCount: sortedCats.length,
      itemBuilder: (context, index) {
        final category = sortedCats[index];
        final items = grouped[category]!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
              child: Row(
                children: [
                  Icon(Icons.folder_open_rounded,
                      color: _kAmarilloOscuro, size: 20),
                  const SizedBox(width: 10),
                  Text(category,
                      style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: _kAmarilloOscuro)),
                  const SizedBox(width: 12),
                  Expanded(
                      child:
                          Divider(color: _kAmarilloOscuro.withOpacity(0.2))),
                ],
              ),
            ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: items.length,
              onReorder: (o, n) => _onReorderWithinCategory(category, items, o, n),
              itemBuilder: (context, idx) => _buildBankCard(items[idx], idx),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBankCard(Pregunta pregunta, int indexInGroup) {
    return Card(
      key: ValueKey(pregunta.id),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shadowColor: _kAmarillo.withOpacity(0.1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: pregunta.activa
                ? _kAmarillo.withOpacity(0.25)
                : Colors.grey.withOpacity(0.15)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            ListTile(
              contentPadding: const EdgeInsets.only(left: 8, right: 12),
              leading: ReorderableDragStartListener(
                index: indexInGroup,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: _kAmarillo.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.drag_indicator_rounded,
                      color: _kAmarilloOscuro, size: 20),
                ),
              ),
              title: Text(pregunta.texto,
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color:
                          pregunta.activa ? Colors.black87 : Colors.grey[600])),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _tag(pregunta.tipoRespuesta.toUpperCase(), _kNaranja),
                    _tag(pregunta.activa ? 'EN APIARIO' : 'NO USADA',
                        pregunta.activa ? _kAzul : Colors.grey),
                    if (pregunta.obligatoria)
                      _tag('OBLIGATORIA', Colors.redAccent),
                  ],
                ),
              ),
              trailing: Switch(
                value: pregunta.activa,
                activeColor: _kVerde,
                activeTrackColor: _kVerde.withOpacity(0.3),
                onChanged: (val) => ref
                    .read(questionsControllerProvider.notifier)
                    .updatePregunta(pregunta.copyWith(activa: val)),
              ),
            ),
            if (pregunta.tipoRespuesta == 'opciones' && pregunta.opciones != null)
              _buildOptionsPreview(pregunta.opciones!),
            if (pregunta.tipoRespuesta == 'numero' &&
                (pregunta.min != null || pregunta.max != null))
              _buildRangePreview(pregunta.min, pregunta.max),
            const Divider(height: 1, indent: 60),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _showPreguntaDialog(pregunta: pregunta),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Editar', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(foregroundColor: _kAmarilloOscuro),
                ),
                TextButton.icon(
                  onPressed: () => _confirmDelete(pregunta),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Eliminar', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withOpacity(0.25))),
      child: Text(text,
          style: GoogleFonts.poppins(
              fontSize: 9, fontWeight: FontWeight.bold, color: color)),
    );
  }

  Widget _buildOptionsPreview(List<String> opciones) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(60, 0, 16, 12),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: opciones
            .map((opt) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey[200]!)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.radio_button_checked,
                          size: 10, color: _kAmarillo),
                      const SizedBox(width: 6),
                      Text(opt,
                          style: GoogleFonts.poppins(
                              fontSize: 11, color: Colors.black54)),
                    ],
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildRangePreview(int? min, int? max) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(60, 0, 16, 12),
      child: Row(
        children: [
          Icon(Icons.linear_scale_rounded, size: 14, color: _kNaranja),
          const SizedBox(width: 8),
          Text('Rango aceptado: ${min ?? "N/A"} a ${max ?? "N/A"}',
              style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: Colors.black54,
                  fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }

  void _onReorderWithinCategory(
      String category, List<Pregunta> categoryItems, int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final reordered = List<Pregunta>.from(categoryItems);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    final preguntas = ref.read(questionsControllerProvider).preguntas;
    final List<String> currentOrderIds = preguntas.map((p) => p.id).toList();
    int catIdx = 0;
    for (int i = 0; i < preguntas.length; i++) {
      if ((preguntas[i].categoria ?? 'Sin Categoría') == category) {
        currentOrderIds[i] = reordered[catIdx].id;
        catIdx++;
      }
    }
    ref
        .read(questionsControllerProvider.notifier)
        .reorderPreguntas(widget.apiaryId, currentOrderIds);
  }

  // ===========================================================================
  // TAB 2 — PREGUNTAS GENERALES DEL APIARIO (banco con is_active = true)
  // ===========================================================================

  Widget _buildApiaryGeneralTab(QuestionsState state) {
    if (state.isLoading && state.preguntas.isEmpty) {
      return const LoadingWidget(message: 'Cargando preguntas...');
    }
    final general = state.preguntas.where((p) => p.activa).toList();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          children: [
            _buildApiaryInfoBanner(),
            if (state.preguntas.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => showSelectApiaryQuestionsSheet(context,
                        apiaryId: widget.apiaryId),
                    icon: const Icon(Icons.library_add_rounded, size: 18),
                    label: Text('Seleccionar del banco',
                        style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600, fontSize: 13)),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: _kAmarilloOscuro,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10))),
                  ),
                ),
              ),
            Expanded(
              child: (state.error != null && state.preguntas.isEmpty)
                  ? _buildErrorState(
                      state.error!,
                      () => ref
                          .read(questionsControllerProvider.notifier)
                          .fetchPreguntas(widget.apiaryId))
                  : state.preguntas.isEmpty
                      ? EmptyStateWidget(
                          icon: Icons.inventory_2_outlined,
                          title: 'El banco está vacío',
                          subtitle:
                              'Agrega preguntas al banco para poder seleccionarlas como preguntas generales del apiario.',
                          actionText: 'Ir al banco',
                          onAction: () => _tab.animateTo(0),
                          color: _kNaranja)
                      : general.isEmpty
                          ? EmptyStateWidget(
                              icon: Icons.playlist_add_check_circle_outlined,
                              title: 'No tienes preguntas generales',
                              subtitle:
                                  'Revisa el banco de preguntas y selecciona las que quieres utilizar de forma general en este apiario.',
                              actionText: 'Seleccionar del banco',
                              onAction: () => showSelectApiaryQuestionsSheet(
                                  context,
                                  apiaryId: widget.apiaryId),
                              color: _kNaranja)
                          : _buildApiaryGeneralList(general),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildApiaryGeneralList(List<Pregunta> general) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
          child: Text(
            'Preguntas generales (${general.length}) — arrastra para ordenar',
            style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600),
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            buildDefaultDragHandles: false,
            itemCount: general.length,
            onReorder: (o, n) => _onReorderApiaryGeneral(general, o, n),
            itemBuilder: (context, idx) => _apiaryGeneralCard(general[idx], idx),
          ),
        ),
      ],
    );
  }

  Widget _apiaryGeneralCard(Pregunta p, int index) {
    return Card(
      key: ValueKey('gen_${p.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 1,
      color: Colors.green[50],
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: _kVerde.withOpacity(0.3)),
      ),
      child: ListTile(
        leading: ReorderableDragStartListener(
          index: index,
          child: Icon(Icons.drag_indicator_rounded, color: Colors.green[700]),
        ),
        title: Text(p.texto,
            style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.green[900])),
        subtitle: Text('${p.categoria ?? "General"} • ${p.tipoRespuesta}',
            style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[600])),
        trailing: IconButton(
          tooltip: 'Quitar del apiario',
          icon: const Icon(Icons.remove_circle_outline, color: Colors.redAccent),
          onPressed: () => ref
              .read(questionsControllerProvider.notifier)
              .updatePregunta(p.copyWith(activa: false)),
        ),
      ),
    );
  }

  void _onReorderApiaryGeneral(
      List<Pregunta> general, int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final reordered = List<Pregunta>.from(general);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    final preguntas = ref.read(questionsControllerProvider).preguntas;
    final List<String> currentOrderIds = preguntas.map((p) => p.id).toList();
    int gi = 0;
    for (int i = 0; i < preguntas.length; i++) {
      if (preguntas[i].activa) {
        currentOrderIds[i] = reordered[gi].id;
        gi++;
      }
    }
    ref
        .read(questionsControllerProvider.notifier)
        .reorderPreguntas(widget.apiaryId, currentOrderIds);
  }

  Widget _buildApiaryInfoBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _kAzul.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kAzul.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: _kAzul, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Son las preguntas del banco activadas para este apiario. Sirven como base de seguimiento y como referencia para configurar cada colmena.',
              style: GoogleFonts.poppins(fontSize: 11, color: _kAzul),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 3 — PREGUNTAS POR COLMENA
  // ===========================================================================

  Widget _buildHiveTab() {
    final beehiveState = ref.watch(beehiveControllerProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          children: [
            _buildHiveSelector(beehiveState),
            Expanded(
              child: _selectedHiveId == null
                  ? EmptyStateWidget(
                      icon: Icons.hive_outlined,
                      title: 'Selecciona una colmena',
                      subtitle:
                          'Elige una colmena para configurar sus preguntas. Cada colmena puede tener preguntas distintas.',
                      color: _kNaranja)
                  : _HiveQuestionsTab(
                      key: ValueKey(_selectedHiveId),
                      apiaryId: widget.apiaryId,
                      hiveId: _selectedHiveId!,
                      onGoToBank: () => _tab.animateTo(0),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHiveSelector(BeehiveState state) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 5)
        ],
        border: Border.all(color: _kAmarillo.withOpacity(0.3)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedHiveId,
          hint: Text('Selecciona una colmena...',
              style: GoogleFonts.poppins(fontSize: 13)),
          isExpanded: true,
          icon: Icon(Icons.hive_rounded, color: _kAmarilloOscuro),
          items: state.beehives
              .map((hive) => DropdownMenuItem(
                  value: hive.id,
                  child: Text('Colmena #${hive.beehiveNumber}',
                      style: GoogleFonts.poppins(fontSize: 13))))
              .toList(),
          onChanged: (hiveId) => setState(() => _selectedHiveId = hiveId),
        ),
      ),
    ).animate().fadeIn();
  }

  // ===========================================================================
  // DIÁLOGOS
  // ===========================================================================

  void _showLoadDefaultsResult(
      ScaffoldMessengerState messenger, int? added, String? errorMsg) {
    String msg;
    Color color;
    if (added == null) {
      msg = errorMsg ?? 'No se pudieron cargar las preguntas predeterminadas.';
      color = Colors.red.shade600;
    } else if (added == 0) {
      msg =
          'Las preguntas ya están actualizadas. No hay nuevas preguntas para agregar.';
      color = _kAzul;
    } else {
      msg = 'Se agregaron $added pregunta(s) predeterminada(s).';
      color = _kVerde;
    }
    messenger.showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.poppins()),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
  }

  void _showQuestionBankDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => Consumer(builder: (context, ref, _) {
        final state = ref.watch(questionsControllerProvider);
        final existingTexts =
            state.preguntas.map((p) => p.texto.trim().toLowerCase()).toSet();
        final missingTemplates = state.templates
            .where((t) => !existingTexts.contains(t.texto.trim().toLowerCase()))
            .toList();

        // Estado local del diálogo: indicador de carga + evita doble clic.
        bool processing = false;

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: SizedBox(
            width: MediaQuery.of(context).size.width * 0.9,
            height: MediaQuery.of(context).size.height * 0.8,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient:
                        LinearGradient(colors: [_kAmarilloOscuro, _kNaranja]),
                    borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(24),
                        topRight: Radius.circular(24)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.library_books,
                              color: Colors.white, size: 28),
                          const SizedBox(width: 12),
                          const Expanded(
                              child: Text('Preguntas predeterminadas',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold))),
                          IconButton(
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.close, color: Colors.white)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            'Importar las predeterminadas NO elimina tus preguntas personalizadas.',
                            style: GoogleFonts.poppins(
                                color: Colors.white.withOpacity(0.9),
                                fontSize: 11)),
                      ),
                      const SizedBox(height: 12),
                      StatefulBuilder(
                        builder: (context, setLocal) {
                          return SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: processing
                                  ? null
                                  : () async {
                                      final messenger =
                                          ScaffoldMessenger.of(context);
                                      setLocal(() => processing = true);
                                      final added = await ref
                                          .read(questionsControllerProvider
                                              .notifier)
                                          .loadDefaults(widget.apiaryId);
                                      final errorMsg = ref
                                          .read(questionsControllerProvider)
                                          .error;
                                      if (!context.mounted) return;
                                      setLocal(() => processing = false);
                                      Navigator.pop(context);
                                      _showLoadDefaultsResult(
                                          messenger, added, errorMsg);
                                    },
                              icon: processing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: _kAmarilloOscuro))
                                  : const Icon(Icons.auto_awesome),
                              label: Text(processing
                                  ? 'Procesando...'
                                  : (missingTemplates.isEmpty
                                      ? 'Agregar predeterminadas'
                                      : 'Importar ${missingTemplates.length} nuevas')),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: _kAmarilloOscuro,
                                  elevation: 0,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12))),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: state.templates.isEmpty
                      ? Center(
                          child: Text('No hay plantillas disponibles.',
                              style: GoogleFonts.poppins(
                                  color: Colors.grey.shade600)))
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: state.templates.length,
                          separatorBuilder: (context, index) =>
                              const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final template = state.templates[idx];
                            final bool exists = existingTexts
                                .contains(template.texto.trim().toLowerCase());
                            return ListTile(
                              leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                      color: exists
                                          ? Colors.grey[100]
                                          : _kVerde.withOpacity(0.1),
                                      shape: BoxShape.circle),
                                  child: Icon(exists ? Icons.check : Icons.add,
                                      color: exists ? Colors.grey : _kVerde,
                                      size: 20)),
                              title: Text(template.texto,
                                  style: TextStyle(
                                      color:
                                          exists ? Colors.grey : Colors.black87,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500)),
                              subtitle: Text(
                                  exists
                                      ? 'Ya en el banco'
                                      : '${template.categoria ?? "General"} • ${template.tipoRespuesta}',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: exists ? _kVerde : Colors.grey)),
                              onTap: exists
                                  ? null
                                  : () {
                                      ref
                                          .read(questionsControllerProvider
                                              .notifier)
                                          .createPregunta(template.copyWith(
                                              apiarioId: widget.apiaryId));
                                      Navigator.pop(context);
                                    },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  void _showPreguntaDialog({Pregunta? pregunta}) {
    showDialog(
      context: context,
      builder: (context) =>
          _PreguntaFormDialog(apiaryId: widget.apiaryId, pregunta: pregunta),
    );
  }

  void _confirmDelete(Pregunta pregunta) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Eliminar pregunta'),
        content: Text(
            '¿Deseas eliminar "${pregunta.texto}" del banco? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () {
                ref
                    .read(questionsControllerProvider.notifier)
                    .deletePregunta(pregunta.id, widget.apiaryId);
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child:
                  const Text('Eliminar', style: TextStyle(color: Colors.white))),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB DE COLMENA (widget propio: estado + feedback)
// =============================================================================

class _HiveQuestionsTab extends ConsumerStatefulWidget {
  final String apiaryId;
  final String hiveId;
  final VoidCallback onGoToBank;
  const _HiveQuestionsTab({
    super.key,
    required this.apiaryId,
    required this.hiveId,
    required this.onGoToBank,
  });

  @override
  ConsumerState<_HiveQuestionsTab> createState() => _HiveQuestionsTabState();
}

class _HiveQuestionsTabState extends ConsumerState<_HiveQuestionsTab> {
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
        backgroundColor: isError ? Colors.red.shade600 : _kVerde,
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

    if (state.isLoading) {
      return const LoadingWidget(message: 'Cargando preguntas de la colmena...');
    }

    final assigned = state.assigned;
    final bool busy = state.isProcessing || state.isSyncing;

    if (state.selections.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.inventory_2_outlined,
        title: 'El banco está vacío',
        subtitle:
            'Agrega preguntas al banco para poder seleccionarlas en esta colmena.',
        actionText: 'Ir al banco',
        onAction: widget.onGoToBank,
        color: _kNaranja,
      );
    }

    return Column(
      children: [
        _buildToolbar(busy, controller),
        if (busy) const LinearProgressIndicator(minHeight: 2, color: _kNaranja),
        Expanded(
          child: assigned.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.playlist_add_check_circle_outlined,
                  title: 'No tienes preguntas seleccionadas',
                  subtitle:
                      'Revisa el banco de preguntas y selecciona las que quieres utilizar en esta colmena. También puedes traer las generales del apiario con "Sincronizar".',
                  actionText: 'Seleccionar del banco',
                  onAction: () => showAddBankQuestionsSheet(context,
                      apiaryId: widget.apiaryId, hiveId: widget.hiveId),
                  color: _kNaranja,
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Text(
                        'Preguntas de esta colmena (${assigned.length})',
                        style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade600),
                      ),
                    ),
                    ...assigned.map((s) => _assignedCard(s, controller)),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildToolbar(bool busy, HiveQuestionsSelectionController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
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
                  backgroundColor: _kAmarilloOscuro,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
            ),
          ),
          const SizedBox(width: 8),
          _SyncButton(
            busy: busy,
            onSync: () =>
                controller.syncFromApiary(widget.apiaryId, widget.hiveId),
            onReconcile: () =>
                controller.reconcile(widget.apiaryId, widget.hiveId),
          ),
        ],
      ),
    );
  }

  Widget _assignedCard(
      HiveQuestionSelection s, HiveQuestionsSelectionController controller) {
    final bool busy = ref.watch(hiveQuestionsSelectionProvider(widget.hiveId)
        .select((st) => st.isProcessing || st.isSyncing));
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 1,
      color: s.hiveActive ? Colors.green[50] : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: s.hiveActive
                ? _kVerde.withOpacity(0.3)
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
              activeColor: _kVerde,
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
    );
  }
}

class _SyncButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onSync;
  final VoidCallback onReconcile;
  const _SyncButton(
      {required this.busy, required this.onSync, required this.onReconcile});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      enabled: !busy,
      onSelected: (v) => v == 'sync' ? onSync() : onReconcile(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'sync',
          child: Row(children: [
            const Icon(Icons.sync, size: 18, color: _kVerde),
            const SizedBox(width: 8),
            Text('Traer generales del apiario',
                style: GoogleFonts.poppins(fontSize: 13)),
          ]),
        ),
        PopupMenuItem(
          value: 'reconcile',
          child: Row(children: [
            const Icon(Icons.cleaning_services_rounded,
                size: 18, color: _kNaranja),
            const SizedBox(width: 8),
            Text('Sincronizar y limpiar',
                style: GoogleFonts.poppins(fontSize: 13)),
          ]),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: busy ? Colors.grey.shade400 : _kAzul,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.sync, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Text('Sincronizar',
                style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
            const Icon(Icons.arrow_drop_down, size: 18, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// FORMULARIO CREAR / EDITAR PREGUNTA (banco)
// =============================================================================

class _PreguntaFormDialog extends ConsumerStatefulWidget {
  final String apiaryId;
  final Pregunta? pregunta;
  const _PreguntaFormDialog({required this.apiaryId, this.pregunta});
  @override
  ConsumerState<_PreguntaFormDialog> createState() => _PreguntaFormDialogState();
}

class _PreguntaFormDialogState extends ConsumerState<_PreguntaFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _preguntaController;
  late TextEditingController _categoryController;
  late TextEditingController _minController;
  late TextEditingController _maxController;
  final List<TextEditingController> _opcionesControllers = [];

  late String _tipoRespuesta;
  late bool _obligatoria;
  String? _selectedCategoryValue;
  bool _isAddingNewCategory = false;

  @override
  void initState() {
    super.initState();
    final isEdit = widget.pregunta != null;
    _preguntaController =
        TextEditingController(text: isEdit ? widget.pregunta!.texto : '');
    _categoryController = TextEditingController(
        text: isEdit ? (widget.pregunta!.categoria ?? 'General') : 'General');
    _minController =
        TextEditingController(text: isEdit ? widget.pregunta!.min?.toString() : '');
    _maxController =
        TextEditingController(text: isEdit ? widget.pregunta!.max?.toString() : '');

    _tipoRespuesta = isEdit ? widget.pregunta!.tipoRespuesta : 'texto';
    _obligatoria = isEdit ? widget.pregunta!.obligatoria : false;
    _selectedCategoryValue = isEdit ? widget.pregunta!.categoria : 'General';

    if (isEdit && widget.pregunta!.opciones != null) {
      for (final opt in widget.pregunta!.opciones!) {
        _opcionesControllers.add(TextEditingController(text: opt));
      }
    }
    _ensureMinimumOptions();
  }

  void _ensureMinimumOptions() {
    if (_tipoRespuesta == 'opciones' && _opcionesControllers.length < 2) {
      while (_opcionesControllers.length < 2) {
        _opcionesControllers.add(TextEditingController());
      }
    }
  }

  @override
  void dispose() {
    _preguntaController.dispose();
    _categoryController.dispose();
    _minController.dispose();
    _maxController.dispose();
    for (final c in _opcionesControllers) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _inputDecor(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: GoogleFonts.poppins(fontSize: 14),
      prefixIcon: Icon(icon, color: _kAmarillo, size: 20),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kAmarillo, width: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(questionsControllerProvider);
    List<String> categories =
        state.preguntas.map((p) => p.categoria ?? 'General').toSet().toList();
    if (!categories.contains('General')) categories.add('General');
    categories.sort();
    final bool isEdit = widget.pregunta != null;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: [
          Icon(isEdit ? Icons.edit_rounded : Icons.add_circle_rounded,
              color: _kAmarillo),
          const SizedBox(width: 12),
          Text(isEdit ? 'Editar Pregunta' : 'Nueva Pregunta',
              style:
                  GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 18)),
        ],
      ),
      content: SizedBox(
        width: 450,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                TextFormField(
                  controller: _preguntaController,
                  style: GoogleFonts.poppins(fontSize: 14),
                  decoration: _inputDecor('Texto de la Pregunta', Icons.help_outline),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'La pregunta es requerida'
                      : null,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _isAddingNewCategory
                      ? 'NEW'
                      : (categories.contains(_selectedCategoryValue)
                          ? _selectedCategoryValue
                          : 'General'),
                  style: GoogleFonts.poppins(fontSize: 14, color: Colors.black87),
                  decoration: _inputDecor('Categoría', Icons.folder_open),
                  items: [
                    ...categories.map((c) => DropdownMenuItem(
                        value: c, child: Text(c, style: GoogleFonts.poppins()))),
                    DropdownMenuItem(
                        value: 'NEW',
                        child: Text('+ Crear nueva categoría',
                            style: GoogleFonts.poppins(
                                color: Colors.orange,
                                fontWeight: FontWeight.bold))),
                  ],
                  onChanged: (v) => setState(() {
                    if (v == 'NEW') {
                      _isAddingNewCategory = true;
                      _categoryController.clear();
                    } else {
                      _isAddingNewCategory = false;
                      _selectedCategoryValue = v;
                      _categoryController.text = v!;
                    }
                  }),
                ),
                if (_isAddingNewCategory) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _categoryController,
                    style: GoogleFonts.poppins(fontSize: 14),
                    decoration: _inputDecor(
                        'Nombre de Categoría', Icons.create_new_folder_outlined),
                    validator: (v) => _isAddingNewCategory &&
                            (v == null || v.trim().isEmpty)
                        ? 'Ingresa un nombre'
                        : null,
                  ),
                ],
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _tipoRespuesta,
                  style: GoogleFonts.poppins(fontSize: 14, color: Colors.black87),
                  decoration: _inputDecor('Tipo de Respuesta', Icons.input_rounded),
                  items: const [
                    DropdownMenuItem(value: 'texto', child: Text('TEXTO')),
                    DropdownMenuItem(value: 'numero', child: Text('NÚMERO')),
                    DropdownMenuItem(value: 'opciones', child: Text('OPCIONES')),
                  ],
                  onChanged: (v) => setState(() {
                    _tipoRespuesta = v!;
                    _ensureMinimumOptions();
                  }),
                ),
                if (_tipoRespuesta == 'numero') ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                          child: TextFormField(
                              controller: _minController,
                              keyboardType: TextInputType.number,
                              style: GoogleFonts.poppins(fontSize: 14),
                              decoration:
                                  _inputDecor('Mínimo', Icons.arrow_downward))),
                      const SizedBox(width: 12),
                      Expanded(
                          child: TextFormField(
                              controller: _maxController,
                              keyboardType: TextInputType.number,
                              style: GoogleFonts.poppins(fontSize: 14),
                              decoration:
                                  _inputDecor('Máximo', Icons.arrow_upward))),
                    ],
                  ),
                ],
                if (_tipoRespuesta == 'opciones') ...[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Opciones:',
                          style: GoogleFonts.poppins(
                              fontWeight: FontWeight.bold, fontSize: 13)),
                      TextButton.icon(
                        onPressed: () => setState(
                            () => _opcionesControllers.add(TextEditingController())),
                        icon: const Icon(Icons.add, size: 16),
                        label:
                            Text('Añadir', style: GoogleFonts.poppins(fontSize: 12)),
                        style: TextButton.styleFrom(foregroundColor: _kVerde),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._opcionesControllers.asMap().entries.map((entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                                child: TextFormField(
                              controller: entry.value,
                              style: GoogleFonts.poppins(fontSize: 13),
                              decoration: _inputDecor('Opción ${entry.key + 1}',
                                  Icons.radio_button_checked),
                              validator: (v) => _tipoRespuesta == 'opciones' &&
                                      (v == null || v.trim().isEmpty)
                                  ? 'Requerido'
                                  : null,
                            )),
                            if (_opcionesControllers.length > 2)
                              IconButton(
                                  onPressed: () => setState(() =>
                                      _opcionesControllers.removeAt(entry.key)),
                                  icon: const Icon(Icons.remove_circle_outline,
                                      color: Colors.redAccent, size: 20)),
                          ],
                        ),
                      )),
                ],
                const SizedBox(height: 4),
                CheckboxListTile(
                  title: Text('Respuesta obligatoria',
                      style: GoogleFonts.poppins(fontSize: 14)),
                  value: _obligatoria,
                  activeColor: _kAmarillo,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) => setState(() => _obligatoria = v!),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancelar',
                style: GoogleFonts.poppins(color: Colors.grey[600]))),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
              backgroundColor: _kAmarillo,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              String texto = _preguntaController.text.trim();
              if (!texto.startsWith('¿')) texto = '¿$texto';
              if (!texto.endsWith('?')) texto = '$texto?';

              final p = Pregunta(
                id: widget.pregunta?.id ?? '',
                apiarioId: widget.apiaryId,
                texto: texto,
                tipoRespuesta: _tipoRespuesta,
                categoria: _categoryController.text.trim(),
                obligatoria: _obligatoria,
                orden: widget.pregunta?.orden ?? 0,
                min: _tipoRespuesta == 'numero'
                    ? int.tryParse(_minController.text)
                    : null,
                max: _tipoRespuesta == 'numero'
                    ? int.tryParse(_maxController.text)
                    : null,
                opciones: _tipoRespuesta == 'opciones'
                    ? _opcionesControllers.map((c) => c.text.trim()).toList()
                    : null,
                activa: widget.pregunta?.activa ?? true,
              );

              if (widget.pregunta != null) {
                ref.read(questionsControllerProvider.notifier).updatePregunta(p);
              } else {
                ref.read(questionsControllerProvider.notifier).createPregunta(p);
              }
              Navigator.pop(context);
            }
          },
          child: Text(widget.pregunta != null ? 'Actualizar' : 'Guardar',
              style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
