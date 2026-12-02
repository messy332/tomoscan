import 'dart:io';

import 'package:flutter/material.dart';

import '../models/scan_result.dart';
import 'animated_tomato_icon.dart';
import 'model_evaluation_screen.dart';

const _tomato = Color(0xFFFF4F1F);
const _tomatoDark = Color(0xFFE83C16);
const _ink = Color(0xFF252525);
const _muted = Color(0xFF858585);
const _line = Color(0xFFECEAE7);

Color maturityColor(String stage) {
  switch (stage.toLowerCase()) {
    case 'ripe':
      return _tomato;
    case 'unripe':
      return const Color(0xFF398452);
    case 'overripe':
      return const Color(0xFF9B5947);
    default:
      return _muted;
  }
}

String formatScanDate(DateTime date) {
  final local = date.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final scanDay = DateTime(local.year, local.month, local.day);
  final time = TimeOfDay.fromDateTime(local).formatFromDateTime();
  if (scanDay == today) return 'Today, $time';
  if (scanDay == today.subtract(const Duration(days: 1))) {
    return 'Yesterday, $time';
  }
  return '${local.day}/${local.month}/${local.year}, $time';
}

extension on TimeOfDay {
  String formatFromDateTime() {
    final hour = hourOfPeriod == 0 ? 12 : hourOfPeriod;
    final minuteText = minute.toString().padLeft(2, '0');
    final period = this.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minuteText $period';
  }
}

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({
    super.key,
    required this.userName,
    required this.userEmail,
    required this.userRole,
    required this.scans,
    required this.onScan,
    required this.onCamera,
    required this.onGallery,
    required this.onHistory,
    required this.onProfile,
    required this.onRefresh,
  });

  final String? userName;
  final String? userEmail;
  final String userRole;
  final Future<List<HistoryItem>> scans;
  final VoidCallback onScan;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onHistory;
  final VoidCallback onProfile;
  final Future<void> Function() onRefresh;

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  final PageController _pageController = PageController(viewportFraction: 0.88);
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.userName?.trim().split(' ').first;
    return FutureBuilder<List<HistoryItem>>(
      future: widget.scans,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <HistoryItem>[];
        return RefreshIndicator(
          color: _tomato,
          onRefresh: widget.onRefresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            children: [
              Row(
                children: [
                  const AnimatedTomatoIcon(size: 24),
                  const SizedBox(width: 8),
                  const Text(
                    'TomoScan',
                    style: TextStyle(
                      color: _tomatoDark,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Profile',
                    onPressed: widget.onProfile,
                    icon: CircleAvatar(
                      radius: 17,
                      backgroundColor: const Color(0xFFFFE8DF),
                      child: Text(
                        _initial(widget.userName),
                        style: const TextStyle(
                          color: _tomatoDark,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Hello, ${name == null || name.isEmpty ? 'Farmer' : name}',
                style: const TextStyle(
                  color: _ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              _ScanHero(onTap: widget.onScan),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.center_focus_weak_rounded,
                      title: 'Live camera scan',
                      subtitle: 'Scan a tomato',
                      onTap: widget.onCamera,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.photo_library_outlined,
                      title: 'Upload from gallery',
                      subtitle: 'Choose a photo',
                      onTap: widget.onGallery,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              Row(
                children: [
                  const Text(
                    'Recent scans',
                    style: TextStyle(
                      color: _ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: widget.onHistory,
                    child: const Text(
                      'View all',
                      style: TextStyle(
                        color: _tomatoDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (snapshot.connectionState == ConnectionState.waiting &&
                  items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (snapshot.hasError)
                _InlineNotice(
                  icon: const Icon(Icons.cloud_off_outlined),
                  message: 'Could not load recent scans. Pull down to retry.',
                )
              else if (items.isEmpty)
                _InlineNotice(
                  icon: const AnimatedTomatoIcon(size: 22),
                  message: 'Your scans will show up here.',
                )
              else ...[
                SizedBox(
                  height: 200,
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: items.take(3).length,
                    onPageChanged: (page) =>
                        setState(() => _currentPage = page),
                    itemBuilder: (context, index) {
                      final item = items.elementAt(index);
                      return _ScanCarouselCard(item: item);
                    },
                  ),
                ),
                const SizedBox(height: 10),
                // Dot indicators
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    items.take(3).length,
                    (index) => AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: _currentPage == index ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _currentPage == index
                            ? _tomato
                            : const Color(0xFFD9D9D9),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ScanHero extends StatelessWidget {
  const _ScanHero({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 190),
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_tomato, Color(0xFFF23D17)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'YOUR HARVEST, SIMPLIFIED',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Scan tomato maturity',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  'Check if it is unripe, ripe, or overripe.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: onTap,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Let’s check your harvest',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(width: 6),
                      Icon(Icons.arrow_forward, color: Colors.white, size: 15),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: Colors.white,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Start a scan',
              onPressed: onTap,
              icon: const Icon(Icons.camera_alt_outlined, color: _tomato),
              iconSize: 24,
              padding: const EdgeInsets.all(15),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF3F2F0),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: _tomato, size: 19),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanCarouselCard extends StatelessWidget {
  const _ScanCarouselCard({required this.item});

  final HistoryItem item;

  @override
  Widget build(BuildContext context) {
    final color = maturityColor(item.tflitePrediction);
    final imagePath = item.imagePath;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Background: real scan image or asset fallback by stage.
            // Image.file errorBuilder handles missing/deleted files gracefully.
            if (imagePath != null)
              Image.file(
                File(imagePath),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Image.asset(
                  'assets/images/${item.tflitePrediction.toLowerCase()}.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) => Container(
                    color: color.withValues(alpha: 0.12),
                    child: const Center(
                      child: Text('🍅', style: TextStyle(fontSize: 64)),
                    ),
                  ),
                ),
              )
            else
              Image.asset(
                'assets/images/${item.tflitePrediction.toLowerCase()}.jpg',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Container(
                  color: color.withValues(alpha: 0.12),
                  child: const Center(
                    child: Text('🍅', style: TextStyle(fontSize: 64)),
                  ),
                ),
              ),
            // Gradient overlay for readability
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.55),
                    ],
                    stops: const [0.45, 1.0],
                  ),
                ),
              ),
            ),
            // Stage pill + date at bottom
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      formatScanDate(item.createdAt),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      item.tflitePrediction.isEmpty
                          ? 'Unknown'
                          : item.tflitePrediction[0].toUpperCase() +
                              item.tflitePrediction.substring(1),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({required this.icon, required this.message});

  final Widget icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 17),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class StatisticsTab extends StatefulWidget {
  const StatisticsTab({
    super.key,
    required this.scans,
    required this.onRefresh,
  });

  final Future<List<HistoryItem>> scans;
  final Future<void> Function() onRefresh;

  @override
  State<StatisticsTab> createState() => _StatisticsTabState();
}

class _StatisticsTabState extends State<StatisticsTab> {
  int _days = 7;
  String _search = '';
  DateTime? _dateFrom;
  DateTime? _dateTo;

  static const _dayOptions = [7, 30, 90];

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/'
      '${d.year}';

  Future<void> _pickDate(bool isFrom) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (isFrom ? _dateFrom : _dateTo) ?? now,
      firstDate: DateTime(2024),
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
        if (_dateFrom != null && _dateFrom!.isAfter(picked)) _dateFrom = picked;
      }
    });
  }

  void _clearDates() => setState(() {
        _dateFrom = null;
        _dateTo = null;
      });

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
                    child: _StatDateButton(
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
                    child: _StatDateButton(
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<HistoryItem>>(
      future: widget.scans,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <HistoryItem>[];

        // Day-range filter
        var items = all
            .where((item) => item.createdAt
                .isAfter(DateTime.now().subtract(Duration(days: _days))))
            .toList();

        // Custom date range overrides day range
        if (_dateFrom != null || _dateTo != null) {
          items = all.where((item) {
            final d = item.createdAt.toLocal();
            final fromOk =
                _dateFrom == null || !d.isBefore(_dateFrom!);
            final toOk = _dateTo == null ||
                !d.isAfter(_dateTo!.add(const Duration(days: 1)));
            return fromOk && toOk;
          }).toList();
        }

        // Search filter
        final query = _search.trim().toLowerCase();
        if (query.isNotEmpty) {
          items = items.where((item) {
            final text =
                '${item.tflitePrediction} ${formatScanDate(item.createdAt)}'
                    .toLowerCase();
            return text.contains(query);
          }).toList();
        }

        final counts = <String, int>{
          'unripe': 0,
          'ripe': 0,
          'overripe': 0,
        };
        var confidenceTotal = 0.0;
        for (final item in items) {
          counts.update(
            item.tflitePrediction.toLowerCase(),
            (v) => v + 1,
            ifAbsent: () => 0,
          );
          confidenceTotal += item.tfliteConfidence;
        }
        final average =
            items.isEmpty ? 0.0 : confidenceTotal / items.length;

        return RefreshIndicator(
          color: _tomato,
          onRefresh: widget.onRefresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            children: [
              const Text(
                'Statistics',
                style: TextStyle(
                    color: _ink,
                    fontSize: 24,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'A clearer view of your harvest.',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
              const SizedBox(height: 16),

              // ── Search + date filter ──────────────────────────────────
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: (v) => setState(() => _search = v),
                      decoration: InputDecoration(
                        hintText: 'Search maturity or date',
                        hintStyle: const TextStyle(
                            color: _muted, fontSize: 13),
                        prefixIcon: const Icon(Icons.search,
                            color: _muted, size: 20),
                        filled: true,
                        fillColor: const Color(0xFFF1F0EE),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _showDateFilterSheet,
                    child: Container(
                      height: 46,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12),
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
                            color: (_dateFrom != null || _dateTo != null)
                                ? Colors.white
                                : _muted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Date',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: (_dateFrom != null || _dateTo != null)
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
                    const Icon(Icons.filter_alt_outlined,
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

              // ── Day range pills ───────────────────────────────────────
              Row(
                children: [
                  for (final d in _dayOptions) ...[
                    GestureDetector(
                      onTap: () => setState(() {
                        _days = d;
                        _dateFrom = null;
                        _dateTo = null;
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: _days == d &&
                                  _dateFrom == null &&
                                  _dateTo == null
                              ? _tomato
                              : const Color(0xFFF1F0EE),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '$d days',
                          style: TextStyle(
                            color: _days == d &&
                                    _dateFrom == null &&
                                    _dateTo == null
                                ? Colors.white
                                : _muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${items.length} ${items.length == 1 ? 'scan' : 'scans'}',
                style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 18),

              if (snapshot.connectionState == ConnectionState.waiting &&
                  all.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (snapshot.hasError)
                const _InlineNotice(
                  icon: Icon(Icons.cloud_off_outlined),
                  message:
                      'Could not load scan statistics. Pull down to retry.',
                )
              else if (all.isEmpty)
                const _InlineNotice(
                  icon: Icon(Icons.bar_chart_outlined),
                  message:
                      'Classified scans will appear in your statistics.',
                )
              else if (items.isEmpty)
                const _InlineNotice(
                  icon: Icon(Icons.search_off_rounded),
                  message: 'No scans match your current filters.',
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: _MetricBlock(
                        label: 'Tomatoes scanned',
                        value: '${items.length}',
                        detail: _dateFrom != null || _dateTo != null
                            ? 'Custom date range'
                            : 'In the last $_days days',
                        tint: const Color(0xFFFFF0E9),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricBlock(
                        label: 'Average confidence',
                        value: '${(average * 100).round()}%',
                        detail: 'EfficientNetB0 model',
                        tint: const Color(0xFFEAF3EB),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Text(
                  'Maturity breakdown',
                  style: TextStyle(
                      color: _ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 13),
                for (final stage in ['ripe', 'unripe', 'overripe'])
                  _BreakdownRow(
                    label: stage,
                    count: counts[stage] ?? 0,
                    total: items.length,
                  ),
                const SizedBox(height: 21),
                const Text(
                  'Scans over time',
                  style: TextStyle(
                      color: _ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                _LineGraph(items: items, days: _days),
                const SizedBox(height: 21),
                const Text(
                  'Daily scans',
                  style: TextStyle(
                      color: _ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                _DailyBars(items: items),
                const SizedBox(height: 28),

                // ── Model Evaluation banner ───────────────────────────
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ModelEvaluationScreen(),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE8DF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: _tomato.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _tomato.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.bar_chart_rounded,
                              color: _tomatoDark, size: 22),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Model accuracy & metrics',
                                style: TextStyle(
                                  color: _tomatoDark,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'See how well the AI classifies tomatoes — accuracy, confusion matrix, and per-class scores.',
                                style: TextStyle(
                                    color: _tomatoDark,
                                    fontSize: 11,
                                    height: 1.4),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right,
                            color: _tomatoDark),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
class _StatDateButton extends StatelessWidget {
  const _StatDateButton({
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
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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

class _MetricBlock extends StatelessWidget {
  const _MetricBlock({
    required this.label,
    required this.value,
    required this.detail,
    required this.tint,
  });

  final String label;
  final String value;
  final String detail;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 116),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
          const SizedBox(height: 7),
          Text(
            value,
            style: const TextStyle(
              color: _ink,
              fontSize: 25,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(detail, style: const TextStyle(color: _muted, fontSize: 10)),
        ],
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.label,
    required this.count,
    required this.total,
  });

  final String label;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final color = maturityColor(label);
    final fraction = total == 0 ? 0.0 : count / total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label.isEmpty
                  ? 'Unknown'
                  : label[0].toUpperCase() + label.substring(1),
              style: const TextStyle(color: _ink, fontSize: 12),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 7,
                color: color,
                backgroundColor: const Color(0xFFF0EFED),
              ),
            ),
          ),
          SizedBox(
            width: 55,
            child: Text(
              '$count · ${(fraction * 100).round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayScanCounts {
  const _DayScanCounts({
    required this.total,
    required this.unripe,
    required this.ripe,
    required this.overripe,
  });

  final int total;
  final int unripe;
  final int ripe;
  final int overripe;
}

_DayScanCounts _countsForDay(List<HistoryItem> items, DateTime date) {
  var total = 0;
  var unripe = 0;
  var ripe = 0;
  var overripe = 0;
  for (final item in items) {
    final created = item.createdAt.toLocal();
    if (created.year != date.year ||
        created.month != date.month ||
        created.day != date.day) {
      continue;
    }

    total++;
    switch (item.tflitePrediction.toLowerCase()) {
      case 'unripe':
        unripe++;
      case 'ripe':
        ripe++;
      case 'overripe':
        overripe++;
    }
  }
  return _DayScanCounts(
    total: total,
    unripe: unripe,
    ripe: ripe,
    overripe: overripe,
  );
}

String _dayCountsLabel(DateTime date, _DayScanCounts counts) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${weekdays[date.weekday - 1]}, ${date.month}/${date.day}: '
      '${counts.total} scans · Unripe ${counts.unripe} · '
      'Ripe ${counts.ripe} · Overripe ${counts.overripe}';
}

class _DailyBars extends StatefulWidget {
  const _DailyBars({required this.items});

  final List<HistoryItem> items;

  @override
  State<_DailyBars> createState() => _DailyBarsState();
}

class _DailyBarsState extends State<_DailyBars> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final days = List.generate(7, (index) {
      final date = DateTime(
        today.year,
        today.month,
        today.day,
      ).subtract(Duration(days: 6 - index));
      return (date, _countsForDay(widget.items, date));
    });
    final highest = days.fold<int>(1, (maxCount, day) {
      return day.$2.total > maxCount ? day.$2.total : maxCount;
    });

    final selectedIndex =
        _selectedIndex != null && _selectedIndex! < days.length
        ? _selectedIndex
        : null;
    final selectedDay = selectedIndex == null ? null : days[selectedIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 166,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var index = 0; index < days.length; index++)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _selectedIndex = index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${days[index].$2.total}',
                            style: TextStyle(
                              color: index == selectedIndex
                                  ? _tomatoDark
                                  : _muted,
                              fontSize: 10,
                              fontWeight: index == selectedIndex
                                  ? FontWeight.w800
                                  : FontWeight.normal,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            height: 83 * days[index].$2.total / highest + 4,
                            decoration: BoxDecoration(
                              color: days[index].$2.total == 0
                                  ? const Color(0xFFF1EFED)
                                  : _tomato.withValues(
                                      alpha:
                                          0.45 +
                                          0.55 * days[index].$2.total / highest,
                                    ),
                              borderRadius: BorderRadius.circular(6),
                              border: index == selectedIndex
                                  ? Border.all(color: _tomatoDark, width: 2)
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            const [
                              'M',
                              'T',
                              'W',
                              'T',
                              'F',
                              'S',
                              'S',
                            ][days[index].$1.weekday - 1],
                            style: const TextStyle(color: _muted, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          selectedDay == null
              ? 'Tap a bar to see that day’s scan counts.'
              : _dayCountsLabel(selectedDay.$1, selectedDay.$2),
          style: const TextStyle(color: _muted, fontSize: 11, height: 1.4),
        ),
      ],
    );
  }
}

class _LineGraph extends StatefulWidget {
  const _LineGraph({required this.items, required this.days});

  final List<HistoryItem> items;
  final int days;

  @override
  State<_LineGraph> createState() => _LineGraphState();
}

class _LineGraphState extends State<_LineGraph> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final days = List.generate(widget.days.clamp(1, 90), (index) {
      final date = DateTime(
        today.year,
        today.month,
        today.day,
      ).subtract(Duration(days: widget.days - 1 - index));
      final counts = _countsForDay(widget.items, date);
      return (date, counts);
    });
    final buckets = days.map((day) => day.$2.total.toDouble()).toList();

    final maxVal = buckets.fold<double>(1, (m, v) => v > m ? v : m);
    final selectedIndex =
        _selectedIndex != null && _selectedIndex! < days.length
        ? _selectedIndex
        : null;
    final selectedDay = selectedIndex == null ? null : days[selectedIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 160,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _line),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                if (constraints.maxWidth <= 0 || days.isEmpty) return;
                final index =
                    (details.localPosition.dx /
                            constraints.maxWidth *
                            (days.length - 1))
                        .round()
                        .clamp(0, days.length - 1);
                setState(() => _selectedIndex = index);
              },
              child: CustomPaint(
                painter: _LineGraphPainter(
                  data: buckets,
                  maxVal: maxVal,
                  lineColor: _tomato,
                  fillColor: _tomato.withValues(alpha: 0.08),
                  gridColor: _line,
                  selectedIndex: selectedIndex,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          selectedDay == null
              ? 'Tap the graph to see that day’s scan counts.'
              : _dayCountsLabel(selectedDay.$1, selectedDay.$2),
          style: const TextStyle(color: _muted, fontSize: 11, height: 1.4),
        ),
      ],
    );
  }
}

class _LineGraphPainter extends CustomPainter {
  const _LineGraphPainter({
    required this.data,
    required this.maxVal,
    required this.lineColor,
    required this.fillColor,
    required this.gridColor,
    required this.selectedIndex,
  });

  final List<double> data;
  final double maxVal;
  final Color lineColor;
  final Color fillColor;
  final Color gridColor;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    const hLines = 4;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    for (int i = 0; i <= hLines; i++) {
      final y = size.height * i / hLines;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final n = data.length;
    Offset point(int index) {
      final x = n == 1 ? size.width / 2 : size.width * index / (n - 1);
      final y = size.height - (data[index] / maxVal) * size.height * 0.9;
      return Offset(x, y);
    }

    final fillPath = Path();
    fillPath.moveTo(point(0).dx, size.height);
    for (int i = 0; i < n; i++) {
      final p = point(i);
      if (i == 0) {
        fillPath.lineTo(p.dx, p.dy);
      } else {
        final prev = point(i - 1);
        final cx = (prev.dx + p.dx) / 2;
        fillPath.cubicTo(cx, prev.dy, cx, p.dy, p.dx, p.dy);
      }
    }
    fillPath.lineTo(point(n - 1).dx, size.height);
    fillPath.close();
    canvas.drawPath(fillPath, Paint()..color = fillColor);

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final linePath = Path();
    for (int i = 0; i < n; i++) {
      final p = point(i);
      if (i == 0) {
        linePath.moveTo(p.dx, p.dy);
      } else {
        final prev = point(i - 1);
        final cx = (prev.dx + p.dx) / 2;
        linePath.cubicTo(cx, prev.dy, cx, p.dy, p.dx, p.dy);
      }
    }
    canvas.drawPath(linePath, linePaint);

    if (n <= 15) {
      final dotPaint = Paint()
        ..color = lineColor
        ..style = PaintingStyle.fill;
      final dotBg = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;
      for (int i = 0; i < n; i++) {
        final p = point(i);
        if (data[i] > 0) {
          canvas.drawCircle(p, 4.5, dotBg);
          canvas.drawCircle(p, 3.0, dotPaint);
        }
      }
    }

    if (selectedIndex != null && selectedIndex! < n) {
      final selectedPoint = point(selectedIndex!);
      canvas.drawCircle(
        selectedPoint,
        6,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        selectedPoint,
        4,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(_LineGraphPainter old) =>
      old.data != data ||
      old.maxVal != maxVal ||
      old.selectedIndex != selectedIndex;
}

class ProfileTab extends StatelessWidget {
  const ProfileTab({
    super.key,
    required this.userName,
    required this.userEmail,
    required this.userRole,
    required this.onGuide,
    required this.onLogout,
    this.isGuest = false,
  });

  final String? userName;
  final String? userEmail;
  final String userRole;
  final VoidCallback onGuide;
  final VoidCallback onLogout;
  final bool isGuest;

  @override
  Widget build(BuildContext context) {
    final name = userName?.trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        const Text(
          'Profile',
          style: TextStyle(
            color: _ink,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isGuest
              ? 'Scan tomatoes without creating an account.'
              : 'Your account and harvest activity.',
          style: const TextStyle(color: _muted, fontSize: 13),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            CircleAvatar(
              radius: 29,
              backgroundColor: const Color(0xFFFFE8DF),
              child: Text(
                _initial(userName),
                style: const TextStyle(
                  color: _tomatoDark,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name == null || name.isEmpty ? 'Tomato grower' : name,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    userEmail ?? 'Signed in account',
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Text(
          'Account settings',
          style: TextStyle(
            color: _ink,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        _ProfileAction(
          title: 'Tomato maturity guide',
          subtitle: 'Learn about each maturity stage',
          onTap: onGuide,
        ),
        const SizedBox(height: 8),
        _ProfileAction(
          icon: const Icon(Icons.bar_chart_rounded, color: _tomato, size: 21),
          title: 'Model evaluation',
          subtitle: 'Accuracy, confusion matrix & per-class report',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ModelEvaluationScreen()),
          ),
        ),
        const SizedBox(height: 8),
        if (!isGuest) ...[
          _ProfileAction(
            icon: const Icon(Icons.mail_outline, color: _tomato, size: 21),
            title: 'Signed-in email',
            subtitle: userEmail ?? 'No email available',
            onTap: null,
          ),
          const SizedBox(height: 24),
        ],
        OutlinedButton.icon(
          onPressed: onLogout,
          icon: Icon(isGuest ? Icons.arrow_back : Icons.logout),
          label: Text(isGuest ? 'Exit guest mode' : 'Sign out'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _tomatoDark,
            minimumSize: const Size.fromHeight(48),
            side: const BorderSide(color: Color(0xFFF2C5B7)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final Widget? icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      child: ListTile(
        onTap: onTap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: const BorderSide(color: _line),
        ),
        leading: icon,
        title: Text(
          title,
          style: const TextStyle(
            color: _ink,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: _muted, fontSize: 11),
        ),
        trailing: onTap == null
            ? null
            : const Icon(Icons.chevron_right, color: _muted),
      ),
    );
  }
}

String _initial(String? name) {
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? 'T' : trimmed.characters.first.toUpperCase();
}

// ── Admin panel ───────────────────────────────────────────────────────────────
