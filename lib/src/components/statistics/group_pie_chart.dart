import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// PieChart de distribución de volumen (Σ peso × reps) por grupo muscular.
///
/// Recibe [groupVolumes] como Map<String, double> (grupo → volumen).
/// Si el mapa está vacío muestra un placeholder.
class GroupPieChart extends StatefulWidget {
  final Map<String, double> groupVolumes;

  const GroupPieChart({super.key, required this.groupVolumes});

  @override
  State<GroupPieChart> createState() => _GroupPieChartState();
}

class _GroupPieChartState extends State<GroupPieChart> {
  int _touchedIndex = -1;

  // Paleta fija por grupo muscular (coincide con kMuscleGroups + Otros)
  static const Map<String, Color> _groupColors = {
    'Bíceps': Color(0xFF4FC3F7),   // azul claro
    'Tríceps': Color(0xFF81C784),  // verde
    'Pecho': Color(0xFFFFB74D),    // naranja
    'Espalda': Color(0xFFBA68C8),  // violeta
    'Piernas': Color(0xFFFF8A65),  // salmón
    'Abdominales': Color(0xFF4DB6AC), // teal
    'Otros': Color(0xFF90A4AE),    // gris azulado
  };

  Color _colorFor(String group) =>
      _groupColors[group] ?? Color(0xFF90A4AE + group.hashCode % 0x40);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (widget.groupVolumes.isEmpty) {
      return const SizedBox(
        height: 160,
        child: Center(
          child: Text('Sin datos de grupo muscular registrados.'),
        ),
      );
    }

    final total = widget.groupVolumes.values.fold(0.0, (a, b) => a + b);
    final entries = widget.groupVolumes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Construye secciones
    final sections = <PieChartSectionData>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final pct = e.value / total * 100;
      final isTouched = i == _touchedIndex;
      final radius = isTouched ? 68.0 : 56.0;
      final fontSize = isTouched ? 13.0 : 11.0;

      sections.add(
        PieChartSectionData(
          value: e.value,
          color: _colorFor(e.key),
          radius: radius,
          title: pct >= 5 ? '${pct.toStringAsFixed(0)}%' : '',
          titleStyle: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: fontSize,
            shadows: const [Shadow(blurRadius: 2)],
          ),
          badgeWidget: null,
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 200,
          child: Row(
            children: [
              // ── PieChart ──────────────────────────────────────
              Expanded(
                flex: 5,
                child: PieChart(
                  PieChartData(
                    sections: sections,
                    centerSpaceRadius: 42,
                    sectionsSpace: 2,
                    pieTouchData: PieTouchData(
                      touchCallback: (event, response) {
                        setState(() {
                          if (!event.isInterestedForInteractions ||
                              response == null ||
                              response.touchedSection == null) {
                            _touchedIndex = -1;
                          } else {
                            _touchedIndex =
                                response.touchedSection!.touchedSectionIndex;
                          }
                        });
                      },
                    ),
                  ),
                ),
              ),
              // ── Leyenda ───────────────────────────────────────
              Expanded(
                flex: 4,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < entries.length; i++)
                        _LegendItem(
                          color: _colorFor(entries[i].key),
                          label: entries[i].key,
                          value: entries[i].value,
                          isHighlighted: i == _touchedIndex,
                          textColor: colors.onSurface,
                          subtextColor: colors.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // ── Resumen total ──────────────────────────────────────
        const SizedBox(height: 4),
        Text(
          'Total: ${_formatVolume(total)} kg·reps',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }

  String _formatVolume(double v) {
    if (v >= 1000) {
      return '${(v / 1000).toStringAsFixed(1)}k';
    }
    return v.toStringAsFixed(0);
  }
}

// ── Ítem de leyenda ───────────────────────────────────────────

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;
  final double value;
  final bool isHighlighted;
  final Color textColor;
  final Color subtextColor;

  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
    required this.isHighlighted,
    required this.textColor,
    required this.subtextColor,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isHighlighted ? color.withValues(alpha: 0.15) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight:
                    isHighlighted ? FontWeight.bold : FontWeight.normal,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
