import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../models/scan_result.dart';
import '../services/scan_service.dart';
import 'dashboard_tabs.dart';

const _tomato  = Color(0xFFFF4F1F);
const _ink     = Color(0xFF252525);
const _muted   = Color(0xFF858585);
const _line    = Color(0xFFECEAE7);

const _colorAll      = Color(0xFF5C6BC0);
const _colorRipe     = Color(0xFFFF4F1F);
const _colorUnripe   = Color(0xFF398452);
const _colorOverripe = Color(0xFF9B5947);

class HistoryScreen extends StatefulWidget {
  /// Fix #4 & #5: an optional notifier lets HomeScreen trigger a reload
  /// whenever a new scan is saved or the user switches to this tab.
  /// Incrementing the notifier value causes HistoryScreen to re-fetch.
  const HistoryScreen({super.key, this.refreshNotifier});

  final ValueNotifier<int>? refreshNotifier;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<HistoryItem> _items = [];
  bool _loading = true;
  String? _error;

  // filters
  String   _search    = '';
  String   _stage     = 'All';
  int      _graphDays = 7;
  DateTime? _dateFrom;
  DateTime? _dateTo;

  static const _stages     = ['All', 'Ripe', 'Unripe', 'Overripe'];
  static const _dayOptions = [7, 14, 30];

  @override
  void initState() {
    super.initState();
    _load();
    // Fix #4 & #5: listen to the notifier so HomeScreen can trigger a reload
    // after a scan is saved or when the user switches to this tab.
    widget.refreshNotifier?.addListener(_load);
  }

  @override
  void dispose() {
    widget.refreshNotifier?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final items = await ScanService.instance.getHistory(limit: 250);
      if (!mounted) return;
      setState(() => _items = items);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Could not load scan history. Check your connection.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<HistoryItem> get _filteredItems {
    final query = _search.trim().toLowerCase();
    return _items.where((item) {
      // stage filter
      final stageOk = _stage == 'All' ||
          item.tflitePrediction.toLowerCase() == _stage.toLowerCase();
      // date range filter
      final dateOk = (_dateFrom == null ||
              !item.createdAt.toLocal().isBefore(_dateFrom!)) &&
          (_dateTo == null ||
              !item.createdAt.toLocal()
                  .isAfter(_dateTo!.add(const Duration(days: 1))));
      // text search
      final text =
          '${item.tflitePrediction} ${formatScanDate(item.createdAt)}'
              .toLowerCase();
      final textOk = query.isEmpty || text.contains(query);
      return stageOk && dateOk && textOk;
    }).toList();
  }

  Map<String, int> _countsForDay(DateTime date) {
    int all = 0, ripe = 0, unripe = 0, overripe = 0;
    for (final item in _items) {
      final d = item.createdAt.toLocal();
      if (d.year != date.year || d.month != date.month || d.day != date.day) {
        continue;
      }
      all++;
      switch (item.tflitePrediction.toLowerCase()) {
        case 'ripe':     ripe++;     break;
        case 'unripe':   unripe++;   break;
        case 'overripe': overripe++; break;
      }
    }
    return {'all': all, 'ripe': ripe, 'unripe': unripe, 'overripe': overripe};
  }

  Future<void> _pickDate(bool isFrom) async {
    final now   = DateTime.now();
    final first = DateTime(2024);
    final picked = await showDatePicker(
      context: context,
      initialDate: (isFrom ? _dateFrom : _dateTo) ?? now,
      firstDate: first,
      lastDate: now,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: _tomato),
        ),
        child: child!,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (isFrom) {
        _dateFrom = picked;
        if (_dateTo != null && _dateTo!.isBefore(picked)) _dateTo = picked;
      } else {
        _dateTo = picked;
        if (_dateFrom != null && _dateFrom!.isAfter(picked)) {
          _dateFrom = picked;
        }
      }
    });
  }

  void _clearDates() => setState(() { _dateFrom = null; _dateTo = null; });

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/'
      '${d.year}';

  @override
  Widget build(BuildContext context) {
    final visible = _filteredItems;

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9F7),
        foregroundColor: _ink,
        elevation: 0,
        titleSpacing: 20,
        title: const Text(
          'History',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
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
      // ── Single scrollable page (like Statistics) ──────────────────────────
      body: _loading && _items.isEmpty
          ? const Center(
              child: CircularProgressIndicator(color: _tomato, strokeWidth: 2))
          : _error != null && _items.isEmpty
              ? _buildError()
              : RefreshIndicator(
                  color: _tomato,
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
                    children: [
                      const Text(
                        'Your scans, from field to harvest.',
                        style: TextStyle(color: _muted, fontSize: 13),
                      ),
                      const SizedBox(height: 16),

                      // ── Search + date filter row ────────────────────────
                      Row(
                        children: [
                          // Search field
                          Expanded(
                            child: TextField(
                              onChanged: (v) =>
                                  setState(() => _search = v),
                              decoration: InputDecoration(
                                hintText: 'Search maturity or date',
                                hintStyle: const TextStyle(
                                    color: _muted, fontSize: 13),
                                prefixIcon: const Icon(Icons.search,
                                    color: _muted, size: 20),
                                filled: true,
                                fillColor: const Color(0xFFF1F0EE),
                                contentPadding: const EdgeInsets.symmetric(
                                    vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(13),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Date filter button
                          GestureDetector(
                            onTap: () => _showDateFilterSheet(),
                            child: Container(
                              height: 46,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12),
                              decoration: BoxDecoration(
                                color: (_dateFrom != null || _dateTo != null)
                                    ? _tomato
                                    : const Color(0xFFF1F0EE),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.calendar_month_outlined,
                                    size: 18,
                                    color: (_dateFrom != null ||
                                            _dateTo != null)
                                        ? Colors.white
                                        : _muted,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Date',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: (_dateFrom != null ||
                                              _dateTo != null)
                                          ? Colors.white
                                          : _muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Active date range badge
                      if (_dateFrom != null || _dateTo != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.filter_alt_outlined,
                                size: 13, color: _tomato),
                            const SizedBox(width: 4),
                            Text(
                              '${_dateFrom != null ? _fmtDate(_dateFrom!) : 'Any'}'
                              '  →  '
                              '${_dateTo != null ? _fmtDate(_dateTo!) : 'Any'}',
                              style: const TextStyle(
                                  color: _tomato,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: _clearDates,
                              child: const Icon(Icons.close,
                                  size: 14, color: _tomato),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),

                      // ── Stage chips ─────────────────────────────────────
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final stage in _stages) ...[
                              ChoiceChip(
                                label: Text(stage),
                                selected: _stage == stage,
                                onSelected: (_) =>
                                    setState(() => _stage = stage),
                                selectedColor: _tomato,
                                backgroundColor: Colors.white,
                                labelStyle: TextStyle(
                                  color: _stage == stage
                                      ? Colors.white
                                      : _ink,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                                side: BorderSide(
                                  color: _stage == stage ? _tomato : _line,
                                ),
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4),
                              ),
                              const SizedBox(width: 7),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${visible.length} '
                        '${visible.length == 1 ? 'scan' : 'scans'}',
                        style: const TextStyle(
                            color: _muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 18),

                      // ── Line graph ──────────────────────────────────────
                      _HistoryLineGraph(
                        items: _items,
                        days: _graphDays,
                        countsForDay: _countsForDay,
                      ),
                      const SizedBox(height: 10),

                      // ── Day range selector ──────────────────────────────
                      Row(
                        children: [
                          for (final d in _dayOptions) ...[
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _graphDays = d),
                              child: AnimatedContainer(
                                duration:
                                    const Duration(milliseconds: 150),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _graphDays == d
                                      ? _tomato
                                      : const Color(0xFFF1F0EE),
                                  borderRadius:
                                      BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${d}d',
                                  style: TextStyle(
                                    color: _graphDays == d
                                        ? Colors.white
                                        : _muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                      const SizedBox(height: 24),

                      // ── Donut + Pie ──────────────────────────────────────
                      if (_items.isNotEmpty) ...[
                        const Text(
                          'Maturity distribution',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 13),
                        _ChartsRow(items: _items),
                        const SizedBox(height: 24),
                      ],

                      // ── Scan list ────────────────────────────────────────
                      const Text(
                        'Scan records',
                        style: TextStyle(
                          color: _ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 13),

                      if (visible.isEmpty)
                        _buildEmpty()
                      else
                        for (int i = 0; i < visible.length; i++) ...[
                          _HistoryRow(item: visible[i]),
                          if (i < visible.length - 1)
                            const SizedBox(height: 9),
                        ],
                    ],
                  ),
                ),
    );
  }

  void _showDateFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Filter by date',
                      style: TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (_dateFrom != null || _dateTo != null)
                    TextButton(
                      onPressed: () {
                        _clearDates();
                        Navigator.pop(ctx);
                      },
                      child: const Text('Clear',
                          style: TextStyle(color: _tomato)),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _DatePickerButton(
                      label: 'From',
                      value: _dateFrom,
                      onTap: () async {
                        await _pickDate(true);
                        setSheet(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _DatePickerButton(
                      label: 'To',
                      value: _dateTo,
                      onTap: () async {
                        await _pickDate(false);
                        setSheet(() {});
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(
                    backgroundColor: _tomato,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13)),
                  ),
                  child: const Text('Apply',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildError() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, color: _muted, size: 38),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );

  Widget _buildEmpty() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            if (_items.isNotEmpty)
              const Icon(Icons.search_off_rounded, color: _muted, size: 38),
            const SizedBox(height: 12),
            Text(
              _items.isEmpty ? 'No scans yet' : 'No matching scans',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: _ink, fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            Text(
              _items.isEmpty
                  ? 'Classify a tomato and it will appear here.'
                  : 'Try adjusting your search or filters.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
          ],
        ),
      );
}

// ── Date picker button ────────────────────────────────────────────────────────

class _DatePickerButton extends StatelessWidget {
  const _DatePickerButton({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/'
      '${d.year}';

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: value != null
              ? _tomato.withValues(alpha: 0.08)
              : const Color(0xFFF1F0EE),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: value != null ? _tomato : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.calendar_today_outlined,
                size: 15,
                color: value != null ? _tomato : _muted),
            const SizedBox(width: 7),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        color: value != null ? _tomato : _muted,
                        fontSize: 10)),
                Text(
                  value != null ? _fmt(value!) : 'Any',
                  style: TextStyle(
                    color: value != null ? _tomato : _ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── History Line Graph ────────────────────────────────────────────────────────

class _HistoryLineGraph extends StatefulWidget {
  const _HistoryLineGraph({
    required this.items,
    required this.days,
    required this.countsForDay,
  });

  final List<HistoryItem> items;
  final int days;
  final Map<String, int> Function(DateTime) countsForDay;

  @override
  State<_HistoryLineGraph> createState() => _HistoryLineGraphState();
}

class _HistoryLineGraphState extends State<_HistoryLineGraph> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final dayData = List.generate(widget.days, (i) {
      final date = DateTime(today.year, today.month, today.day)
          .subtract(Duration(days: widget.days - 1 - i));
      return (date, widget.countsForDay(date));
    });

    final allSeries      = dayData.map((d) => d.$2['all']!.toDouble()).toList();
    final ripeSeries     = dayData.map((d) => d.$2['ripe']!.toDouble()).toList();
    final unripeSeries   = dayData.map((d) => d.$2['unripe']!.toDouble()).toList();
    final overripeSeries = dayData.map((d) => d.$2['overripe']!.toDouble()).toList();
    final maxVal = allSeries.fold<double>(1, (m, v) => v > m ? v : m);

    int totalAll = 0, totalRipe = 0, totalUnripe = 0, totalOverripe = 0;
    for (final d in dayData) {
      totalAll      += d.$2['all']!;
      totalRipe     += d.$2['ripe']!;
      totalUnripe   += d.$2['unripe']!;
      totalOverripe += d.$2['overripe']!;
    }

    final sel     = _selectedIndex != null && _selectedIndex! < dayData.length
        ? _selectedIndex
        : null;
    final selData = sel == null ? null : dayData[sel];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Count pills
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _CountPill(label: 'All',      count: totalAll,      color: _colorAll),
            _CountPill(label: 'Ripe',     count: totalRipe,     color: _colorRipe),
            _CountPill(label: 'Unripe',   count: totalUnripe,   color: _colorUnripe),
            _CountPill(label: 'Overripe', count: totalOverripe, color: _colorOverripe),
          ],
        ),
        const SizedBox(height: 10),

        // Graph
        Container(
          height: 180,
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _line),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                if (constraints.maxWidth <= 0 || dayData.isEmpty) return;
                final index =
                    (details.localPosition.dx /
                            constraints.maxWidth *
                            (dayData.length - 1))
                        .round()
                        .clamp(0, dayData.length - 1);
                setState(() => _selectedIndex = index);
              },
              child: CustomPaint(
                painter: _MultiLineGraphPainter(
                  allData:      allSeries,
                  ripeData:     ripeSeries,
                  unripeData:   unripeSeries,
                  overripeData: overripeSeries,
                  maxVal:       maxVal,
                  gridColor:    _line,
                  selectedIndex: sel,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Legend
        Row(
          children: [
            _LegendDot(color: _colorAll,      label: 'All'),
            const SizedBox(width: 10),
            _LegendDot(color: _colorRipe,     label: 'Ripe'),
            const SizedBox(width: 10),
            _LegendDot(color: _colorUnripe,   label: 'Unripe'),
            const SizedBox(width: 10),
            _LegendDot(color: _colorOverripe, label: 'Overripe'),
          ],
        ),
        const SizedBox(height: 6),

        // Tooltip
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: selData == null
              ? Text(
                  'Tap the graph to see counts for that day.',
                  key: const ValueKey('hint'),
                  style: const TextStyle(color: _muted, fontSize: 11),
                )
              : _DayTooltip(
                  key: ValueKey(sel),
                  date: selData.$1,
                  counts: selData.$2,
                ),
        ),
      ],
    );
  }
}

// ── Multi-line painter ────────────────────────────────────────────────────────

class _MultiLineGraphPainter extends CustomPainter {
  const _MultiLineGraphPainter({
    required this.allData,
    required this.ripeData,
    required this.unripeData,
    required this.overripeData,
    required this.maxVal,
    required this.gridColor,
    required this.selectedIndex,
  });

  final List<double> allData, ripeData, unripeData, overripeData;
  final double maxVal;
  final Color  gridColor;
  final int?   selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final n = allData.length;
    if (n == 0) return;

    final gridPaint = Paint()..color = gridColor..strokeWidth = 0.7;
    for (int i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    Offset pt(List<double> data, int idx) {
      final x = n == 1 ? size.width / 2 : size.width * idx / (n - 1);
      final y = size.height - (data[idx] / maxVal) * size.height * 0.88;
      return Offset(x, y);
    }

    void drawSeries(List<double> data, Color color) {
      if (data.every((v) => v == 0)) return;
      final fill = Path()..moveTo(pt(data, 0).dx, size.height);
      final line = Path();
      for (int i = 0; i < n; i++) {
        final p = pt(data, i);
        if (i == 0) {
          fill.lineTo(p.dx, p.dy);
          line.moveTo(p.dx, p.dy);
        } else {
          final prev = pt(data, i - 1);
          final cx = (prev.dx + p.dx) / 2;
          fill.cubicTo(cx, prev.dy, cx, p.dy, p.dx, p.dy);
          line.cubicTo(cx, prev.dy, cx, p.dy, p.dx, p.dy);
        }
      }
      fill.lineTo(pt(data, n - 1).dx, size.height);
      fill.close();
      canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.07));
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
      if (n <= 14) {
        for (int i = 0; i < n; i++) {
          if (data[i] > 0) {
            canvas.drawCircle(pt(data, i), 4.0, Paint()..color = Colors.white);
            canvas.drawCircle(pt(data, i), 2.8,
                Paint()..color = color..style = PaintingStyle.fill);
          }
        }
      }
    }

    drawSeries(overripeData, _colorOverripe);
    drawSeries(unripeData,   _colorUnripe);
    drawSeries(ripeData,     _colorRipe);
    drawSeries(allData,      _colorAll);

    if (selectedIndex != null && selectedIndex! < n) {
      final x = n == 1 ? size.width / 2 : size.width * selectedIndex! / (n - 1);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height),
          Paint()..color = _ink.withValues(alpha: 0.15)..strokeWidth = 1.2);
      for (final e in [
        (allData, _colorAll), (ripeData, _colorRipe),
        (unripeData, _colorUnripe), (overripeData, _colorOverripe),
      ]) {
        if (e.$1[selectedIndex!] > 0) {
          final p = pt(e.$1, selectedIndex!);
          canvas.drawCircle(p, 5.5, Paint()..color = Colors.white);
          canvas.drawCircle(p, 3.8,
              Paint()..color = e.$2..style = PaintingStyle.fill);
        }
      }
      final av = allData[selectedIndex!].toInt();
      if (av > 0) {
        final p  = pt(allData, selectedIndex!);
        final tp = TextPainter(
          text: TextSpan(
            text: '$av',
            style: const TextStyle(
                color: _colorAll, fontSize: 10, fontWeight: FontWeight.w700),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas,
            Offset((p.dx - tp.width / 2).clamp(0, size.width - tp.width),
                max(0, p.dy - tp.height - 5)));
      }
    }
  }

  @override
  bool shouldRepaint(_MultiLineGraphPainter old) =>
      old.selectedIndex != selectedIndex || old.maxVal != maxVal;
}

// ── Day tooltip ───────────────────────────────────────────────────────────────

class _DayTooltip extends StatelessWidget {
  const _DayTooltip({super.key, required this.date, required this.counts});
  final DateTime date;
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final label = formatScanDate(
      DateTime(date.year, date.month, date.day, 12),
    ).split(',').first;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _line),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(label,
              style: const TextStyle(
                  color: _ink, fontSize: 11, fontWeight: FontWeight.w700)),
          _TooltipCount(label: 'All',      count: counts['all']!,      color: _colorAll),
          _TooltipCount(label: 'Ripe',     count: counts['ripe']!,     color: _colorRipe),
          _TooltipCount(label: 'Unripe',   count: counts['unripe']!,   color: _colorUnripe),
          _TooltipCount(label: 'Overripe', count: counts['overripe']!, color: _colorOverripe),
        ],
      ),
    );
  }
}

class _TooltipCount extends StatelessWidget {
  const _TooltipCount(
      {required this.label, required this.count, required this.color});
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 7, height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 3),
          Text('$label $count',
              style: TextStyle(
                  color: color, fontSize: 10, fontWeight: FontWeight.w700)),
        ],
      );
}

// ── Count pill ────────────────────────────────────────────────────────────────

class _CountPill extends StatelessWidget {
  const _CountPill(
      {required this.label, required this.count, required this.color});
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 7, height: 7,
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text('$label  $count',
                style: TextStyle(
                    color: color, fontSize: 11, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

// ── Legend dot ────────────────────────────────────────────────────────────────

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10, height: 3,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 10, fontWeight: FontWeight.w600)),
        ],
      );
}

// ── Charts row ────────────────────────────────────────────────────────────────

class _ChartsRow extends StatelessWidget {
  const _ChartsRow({required this.items});
  final List<HistoryItem> items;

  @override
  Widget build(BuildContext context) {
    int ripe = 0, unripe = 0, overripe = 0;
    for (final item in items) {
      switch (item.tflitePrediction.toLowerCase()) {
        case 'ripe':     ripe++;     break;
        case 'unripe':   unripe++;   break;
        case 'overripe': overripe++; break;
      }
    }
    final total = ripe + unripe + overripe;
    if (total == 0) return const SizedBox.shrink();

    final segments = [
      _Segment(label: 'Ripe',     count: ripe,     color: _colorRipe),
      _Segment(label: 'Unripe',   count: unripe,   color: _colorUnripe),
      _Segment(label: 'Overripe', count: overripe, color: _colorOverripe),
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _ChartCard(
            title: 'Donut',
            child: _DonutChart(segments: segments, total: total),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ChartCard(
            title: 'Pie',
            child: _PieChart(segments: segments, total: total),
          ),
        ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _line),
        ),
        child: Column(
          children: [
            Text(title,
                style: const TextStyle(
                    color: _ink, fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            child,
          ],
        ),
      );
}

class _Segment {
  const _Segment(
      {required this.label, required this.count, required this.color});
  final String label;
  final int count;
  final Color color;
}

// ── Donut ─────────────────────────────────────────────────────────────────────

class _DonutChart extends StatelessWidget {
  const _DonutChart({required this.segments, required this.total});
  final List<_Segment> segments;
  final int total;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          SizedBox(
            width: 130, height: 130,
            child: CustomPaint(
              painter: _DonutPainter(segments: segments, total: total),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$total',
                        style: const TextStyle(
                            color: _ink,
                            fontSize: 22,
                            fontWeight: FontWeight.w800)),
                    const Text('total',
                        style: TextStyle(color: _muted, fontSize: 10)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _ChartLegend(segments: segments, total: total),
        ],
      );
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.segments, required this.total});
  final List<_Segment> segments;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    if (total == 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final radius = min(cx, cy);
    const sw = 22.0;
    const gap = 0.04;
    final rect =
        Rect.fromCircle(center: Offset(cx, cy), radius: radius - sw / 2);
    double start = -pi / 2;
    for (final seg in segments) {
      if (seg.count == 0) continue;
      final sweep = (seg.count / total) * 2 * pi - gap;
      canvas.drawArc(rect, start, sweep, false,
          Paint()
            ..color = seg.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw
            ..strokeCap = StrokeCap.butt);
      start += sweep + gap;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => false;
}

// ── Pie ───────────────────────────────────────────────────────────────────────

class _PieChart extends StatelessWidget {
  const _PieChart({required this.segments, required this.total});
  final List<_Segment> segments;
  final int total;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          SizedBox(
            width: 130, height: 130,
            child: CustomPaint(
                painter: _PiePainter(segments: segments, total: total)),
          ),
          const SizedBox(height: 12),
          _ChartLegend(segments: segments, total: total),
        ],
      );
}

class _PiePainter extends CustomPainter {
  const _PiePainter({required this.segments, required this.total});
  final List<_Segment> segments;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    if (total == 0) return;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r  = min(cx, cy) - 2;
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: r);
    const gap   = 0.03;
    double start = -pi / 2;
    for (final seg in segments) {
      if (seg.count == 0) continue;
      final sweep = (seg.count / total) * 2 * pi - gap;
      canvas.drawArc(rect, start, sweep, true, Paint()..color = seg.color);
      canvas.drawArc(rect, start, sweep, true,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      final mid = start + sweep / 2;
      final lr  = r * 0.62;
      final lx  = cx + lr * cos(mid);
      final ly  = cy + lr * sin(mid);
      final pct = ((seg.count / total) * 100).round();
      if (pct >= 8) {
        final tp = TextPainter(
          text: TextSpan(
            text: '$pct%',
            style: const TextStyle(
                color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(lx - tp.width / 2, ly - tp.height / 2));
      }
      start += sweep + gap;
    }
  }

  @override
  bool shouldRepaint(_PiePainter old) => false;
}

// ── Chart legend ──────────────────────────────────────────────────────────────

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.segments, required this.total});
  final List<_Segment> segments;
  final int total;

  @override
  Widget build(BuildContext context) => Column(
        children: segments.map((seg) {
          final pct =
              total == 0 ? 0 : ((seg.count / total) * 100).round();
          return Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                Container(
                    width: 9, height: 9,
                    decoration: BoxDecoration(
                        color: seg.color, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(seg.label,
                        style: const TextStyle(color: _ink, fontSize: 11))),
                Text('${seg.count}  ($pct%)',
                    style: TextStyle(
                        color: seg.color,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          );
        }).toList(),
      );
}

// ── History row ───────────────────────────────────────────────────────────────

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.item});
  final HistoryItem item;

  @override
  Widget build(BuildContext context) {
    final color = maturityColor(item.tflitePrediction);
    final stage = item.tflitePrediction.isEmpty
        ? 'Unknown'
        : item.tflitePrediction[0].toUpperCase() +
            item.tflitePrediction.substring(1);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: item.imagePath != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(item.imagePath!),
                      fit: BoxFit.cover,
                      width: 44,
                      height: 44,
                      errorBuilder: (_, e, s) =>
                          const Icon(Icons.photo_camera, size: 20, color: _tomato),
                    ))
                : const Icon(Icons.photo_camera, size: 20, color: _tomato),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(stage,
                    style: TextStyle(
                        color: color,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(
                  '${formatScanDate(item.createdAt)} · '
                  '${(item.tfliteConfidence * 100).round()}% confidence',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: _muted, size: 19),
        ],
      ),
    );
  }
}
