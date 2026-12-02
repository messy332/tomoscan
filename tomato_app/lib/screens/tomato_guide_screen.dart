import 'package:flutter/material.dart';

class TomatoGuideScreen extends StatelessWidget {
  const TomatoGuideScreen({super.key});

  static const _stages = [
    _TomatoStage(
      label: 'Unripe',
      color: Color(0xFF39734A),
      description:
          'Still developing, usually firm and green or yellow-green. Flavor is tart and the flesh has little give.',
      signs: 'Green skin, firm feel, and a clean, fresh stem.',
      use:
          'Leave it to ripen, or use green varieties for pickles and cooked dishes.',
    ),
    _TomatoStage(
      label: 'Ripe',
      color: Color(0xFFE24435),
      description:
          'At peak maturity, with even color and a gentle give when pressed lightly. The aroma is fresh and sweet.',
      signs:
          'Rich red color, smooth skin, and slight softness without bruising.',
      use: 'Enjoy fresh, or use in salads, sandwiches, sauces, and cooking.',
    ),
    _TomatoStage(
      label: 'Overripe',
      color: Color(0xFF9B4A36),
      description:
          'Past peak freshness. It may feel very soft, show wrinkles, or have split skin.',
      signs: 'Deep color, soft spots, wrinkles, or a fermented smell.',
      use:
          'Use promptly in cooked sauces if sound. Discard tomatoes with mold or spoilage.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7EF),
      appBar: AppBar(
        title: const Text('Tomato maturity guide'),
        backgroundColor: const Color(0xFFE24435),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          for (final stage in _stages) _StageCard(stage: stage),
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({required this.stage});

  final _TomatoStage stage;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE6EADF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stage.label,
            style: TextStyle(
              color: stage.color,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          _GuideDetail(label: 'What to expect', value: stage.description),
          const SizedBox(height: 12),
          _GuideDetail(label: 'Signs', value: stage.signs),
          const SizedBox(height: 12),
          _GuideDetail(label: 'What to do', value: stage.use),
        ],
      ),
    );
  }
}

class _GuideDetail extends StatelessWidget {
  const _GuideDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF39734A),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Color(0xFF465449),
            fontSize: 14,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class _TomatoStage {
  const _TomatoStage({
    required this.label,
    required this.color,
    required this.description,
    required this.signs,
    required this.use,
  });

  final String label;
  final Color color;
  final String description;
  final String signs;
  final String use;
}
