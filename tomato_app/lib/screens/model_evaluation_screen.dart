import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _tomato     = Color(0xFFFF4F1F);
const _tomatoDark = Color(0xFFE83C16);
const _ink        = Color(0xFF252525);
const _muted      = Color(0xFF858585);
const _line       = Color(0xFFECEAE7);
const _green      = Color(0xFF398452);
const _brown      = Color(0xFF9B5947);

// ── Entry point ───────────────────────────────────────────────────────────────

class ModelEvaluationScreen extends StatefulWidget {
  const ModelEvaluationScreen({super.key});

  @override
  State<ModelEvaluationScreen> createState() => _ModelEvaluationScreenState();
}

class _ModelEvaluationScreenState extends State<ModelEvaluationScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  int _selectedModel = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await rootBundle.loadString('assets/model_metrics.json');
      if (!mounted) return;
      setState(() => _data = jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9F7),
        foregroundColor: _ink,
        elevation: 0,
        titleSpacing: 16,
        title: const Text(
          'Model Evaluation',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _error != null
          ? _buildError()
          : _data == null
              ? const Center(
                  child: CircularProgressIndicator(
                      color: _tomato, strokeWidth: 2))
              : _buildContent(),
    );
  }

  Widget _buildError() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: _muted, size: 38),
              const SizedBox(height: 12),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted, fontSize: 13)),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );

  Widget _buildContent() {
    final ds     = _data!['dataset'] as Map<String, dynamic>;
    final models = (_data!['models'] as List).cast<Map<String, dynamic>>();
    final model  = models[_selectedModel];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
      children: [
        // ── Subtitle ──────────────────────────────────────────────────────
        const Text(
          'Training results for each classifier on the tomato maturity dataset.',
          style: TextStyle(color: _muted, fontSize: 13),
        ),
        const SizedBox(height: 20),

        // ── Dataset info strip ────────────────────────────────────────────
        _DatasetStrip(ds: ds),
        const SizedBox(height: 24),

        // ── Model selector tabs ───────────────────────────────────────────
        const Text(
          'Select model',
          style: TextStyle(
              color: _ink, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < models.length; i++) ...[
                _ModelTab(
                  label: models[i]['name'] as String,
                  selected: _selectedModel == i,
                  onTap: () => setState(() => _selectedModel = i),
                ),
                if (i < models.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // ── Model description ─────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _tomato.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: _tomato.withValues(alpha: 0.15)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, color: _tomato, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  model['description'] as String,
                  style: const TextStyle(color: _ink, fontSize: 12, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // ── Top metric cards ──────────────────────────────────────────────
        const Text(
          'Overall metrics',
          style: TextStyle(
              color: _ink, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        _MetricCardsGrid(model: model),
        const SizedBox(height: 24),

        // ── Per-class report ──────────────────────────────────────────────
        const Text(
          'Per-class report',
          style: TextStyle(
              color: _ink, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Precision, recall, and F1 broken down by maturity stage.',
          style: TextStyle(color: _muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        _ClassificationReport(model: model),
        const SizedBox(height: 24),

        // ── Confusion matrix ──────────────────────────────────────────────
        const Text(
          'Confusion matrix',
          style: TextStyle(
              color: _ink, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Rows = actual class · Columns = predicted class · Test set only.',
          style: TextStyle(color: _muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        _ConfusionMatrix(model: model),
        const SizedBox(height: 24),

        // ── Reading guide ─────────────────────────────────────────────────
        _ReadingGuide(),
      ],
    );
  }
}

// ── Dataset strip ─────────────────────────────────────────────────────────────

class _DatasetStrip extends StatelessWidget {
  const _DatasetStrip({required this.ds});
  final Map<String, dynamic> ds;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _DatasetStat(
              label: 'Total', value: '${ds['total_images']}'),
          _Divider(),
          _DatasetStat(
              label: 'Train', value: '${ds['train_images']}'),
          _Divider(),
          _DatasetStat(
              label: 'Test', value: '${ds['test_images']}'),
          _Divider(),
          _DatasetStat(
              label: 'Split', value: ds['split'] as String),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 32, color: _line);
}

class _DatasetStat extends StatelessWidget {
  const _DatasetStat({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value,
              style: const TextStyle(
                  color: _ink, fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(color: _muted, fontSize: 10)),
        ],
      );
}

// ── Model selector tab ────────────────────────────────────────────────────────

class _ModelTab extends StatelessWidget {
  const _ModelTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? _tomato : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? _tomato : _line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : _ink,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

// ── Metric cards grid ─────────────────────────────────────────────────────────

class _MetricCardsGrid extends StatelessWidget {
  const _MetricCardsGrid({required this.model});
  final Map<String, dynamic> model;

  String _pct(dynamic v) => v == null
      ? '—'
      : '${((v as num).toDouble() * 100).toStringAsFixed(2)}%';

  @override
  Widget build(BuildContext context) {
    final trainAcc   = model['train_accuracy'];
    final testAcc    = model['test_accuracy'];
    final trainPrec  = model['train_macro_precision'];
    final testPrec   = model['macro_precision'];
    final trainRecall = model['train_macro_recall'];
    final testRecall  = model['macro_recall'];
    final trainF1    = model['train_macro_f1'];
    final testF1     = model['macro_f1'];

    return Column(
      children: [
        // Accuracy row
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.school_outlined,
                label: 'Train accuracy',
                value: _pct(trainAcc),
                note: 'On training set',
                highlight: trainAcc != null &&
                    (trainAcc as num).toDouble() >= 0.95,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                icon: Icons.fact_check_outlined,
                label: 'Test accuracy',
                value: _pct(testAcc),
                note: 'On held-out test set',
                highlight: testAcc != null &&
                    (testAcc as num).toDouble() >= 0.90,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Precision row
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.track_changes_outlined,
                label: 'Train precision',
                value: _pct(trainPrec),
                note: 'Macro avg · training set',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                icon: Icons.track_changes_outlined,
                label: 'Test precision',
                value: _pct(testPrec),
                note: 'Macro avg · test set',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Recall row
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.saved_search_outlined,
                label: 'Train recall',
                value: _pct(trainRecall),
                note: 'Macro avg · training set',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                icon: Icons.saved_search_outlined,
                label: 'Test recall',
                value: _pct(testRecall),
                note: 'Macro avg · test set',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // F1 row
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.balance_outlined,
                label: 'Train F1',
                value: _pct(trainF1),
                note: 'Harmonic mean · training set',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                icon: Icons.balance_outlined,
                label: 'Test F1',
                value: _pct(testF1),
                note: 'Harmonic mean · test set',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.note,
    this.highlight = false,
  });

  final IconData icon;
  final String label, value, note;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: highlight ? _tomato.withValues(alpha: 0.3) : _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _tomato, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: _muted, fontSize: 10),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
                color: _ink, fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(note,
              style: const TextStyle(color: _muted, fontSize: 9)),
        ],
      ),
    );
  }
}

// ── Per-class classification report ──────────────────────────────────────────

class _ClassificationReport extends StatelessWidget {
  const _ClassificationReport({required this.model});
  final Map<String, dynamic> model;

  Color _classColor(String label) {
    switch (label.toLowerCase()) {
      case 'ripe':     return _tomato;
      case 'unripe':   return _green;
      case 'overripe': return _brown;
      default:         return _muted;
    }
  }

  String _pct(dynamic v) =>
      '${((v as num).toDouble() * 100).toStringAsFixed(1)}%';

  @override
  Widget build(BuildContext context) {
    final classes =
        (model['per_class'] as List).cast<Map<String, dynamic>>();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: const [
                Expanded(
                  flex: 3,
                  child: Text('CLASS',
                      style: TextStyle(
                          color: _muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5)),
                ),
                Expanded(
                  child: Text('PREC',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: _muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5)),
                ),
                Expanded(
                  child: Text('RECALL',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: _muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5)),
                ),
                Expanded(
                  child: Text('F1',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: _muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5)),
                ),
                Expanded(
                  child: Text('N',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: _muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5)),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _line),
          for (int i = 0; i < classes.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _classColor(
                                classes[i]['label'] as String),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          classes[i]['label'] as String,
                          style: const TextStyle(
                              color: _ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Text(_pct(classes[i]['precision']),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: _ink, fontSize: 13)),
                  ),
                  Expanded(
                    child: Text(_pct(classes[i]['recall']),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: _ink, fontSize: 13)),
                  ),
                  Expanded(
                    child: Text(_pct(classes[i]['f1']),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: _ink, fontSize: 13)),
                  ),
                  Expanded(
                    child: Text('${classes[i]['support']}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: _muted, fontSize: 13)),
                  ),
                ],
              ),
            ),
            if (i < classes.length - 1)
              const Divider(height: 1, color: _line),
          ],
        ],
      ),
    );
  }
}

// ── Confusion matrix ──────────────────────────────────────────────────────────

class _ConfusionMatrix extends StatelessWidget {
  const _ConfusionMatrix({required this.model});
  final Map<String, dynamic> model;

  @override
  Widget build(BuildContext context) {
    final raw = (model['confusion_matrix'] as List)
        .map((row) => (row as List).map((v) => (v as num).toInt()).toList())
        .toList();

    const labels = ['Unripe', 'Ripe', 'Overripe'];
    final rowSums = raw.map((row) => row.reduce((a, b) => a + b)).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Column headers
          Row(
            children: [
              const Expanded(flex: 2, child: SizedBox()),
              Expanded(
                flex: 5,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final l in labels)
                      Text(
                        'P:$l',
                        style: const TextStyle(
                            color: _muted,
                            fontSize: 9,
                            fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Rows
          for (int r = 0; r < 3; r++) ...[
            Row(
              children: [
                // Row label
                Expanded(
                  flex: 2,
                  child: Text(
                    'A:${labels[r]}',
                    style: const TextStyle(
                        color: _muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w700),
                  ),
                ),
                // Cells
                Expanded(
                  flex: 5,
                  child: Row(
                    children: [
                      for (int c = 0; c < 3; c++)
                        Expanded(
                          child: _ConfusionCell(
                            value: raw[r][c],
                            total: rowSums[r],
                            isCorrect: r == c,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (r < 2) const SizedBox(height: 6),
          ],
          const SizedBox(height: 10),
          const Text(
            'P = Predicted  ·  A = Actual',
            style: TextStyle(color: _muted, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _ConfusionCell extends StatelessWidget {
  const _ConfusionCell({
    required this.value,
    required this.total,
    required this.isCorrect,
  });
  final int value, total;
  final bool isCorrect;

  @override
  Widget build(BuildContext context) {
    final pct = total > 0 ? (value / total * 100).toStringAsFixed(1) : '0.0';
    return Container(
      margin: const EdgeInsets.all(3),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: isCorrect
            ? const Color(0xFFE8F5E9)
            : const Color(0xFFFFF0EE),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isCorrect
              ? _green.withValues(alpha: 0.3)
              : _tomato.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        children: [
          Text(
            '$value',
            style: TextStyle(
              color: isCorrect ? _green : _tomatoDark,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            '$pct%',
            style: TextStyle(
              color: isCorrect
                  ? _green.withValues(alpha: 0.8)
                  : _tomatoDark.withValues(alpha: 0.7),
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reading guide ─────────────────────────────────────────────────────────────

class _ReadingGuide extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.menu_book_outlined, color: _tomato, size: 18),
              SizedBox(width: 8),
              Text(
                'Reading these numbers',
                style: TextStyle(
                    color: _ink, fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _GuideLine(
            term: 'Train accuracy',
            def:
                'How well the model fits its own training data. 100% for tree models is normal (they memorise training data).',
          ),
          _GuideLine(
            term: 'Test accuracy',
            def:
                'How well the model performs on data it has never seen. This is the meaningful number.',
          ),
          _GuideLine(
            term: 'Precision',
            def:
                'Of all the times the model predicted a class, how often was it right.',
          ),
          _GuideLine(
            term: 'Recall',
            def:
                'Of all actual tomatoes of a class, how many did the model correctly identify.',
          ),
          _GuideLine(
            term: 'F1',
            def:
                'Harmonic mean of precision and recall. A single balanced score per class.',
          ),
          _GuideLine(
            term: 'Macro avg',
            def:
                'Each class is weighted equally regardless of how many samples it has.',
          ),
        ],
      ),
    );
  }
}

class _GuideLine extends StatelessWidget {
  const _GuideLine({required this.term, required this.def});
  final String term, def;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RichText(
          text: TextSpan(
            style: const TextStyle(
                color: _ink, fontSize: 12, height: 1.5),
            children: [
              TextSpan(
                text: '$term: ',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(text: def, style: const TextStyle(color: _muted)),
            ],
          ),
        ),
      );
}
