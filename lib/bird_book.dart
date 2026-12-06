import 'package:flutter/material.dart';

import 'birds.dart';
import 'story.dart' show banglaDigits;

const _ink = Color(0xff153e37);
const _paper = Color(0xfffff9e9);
const _muted = Color(0xff496658);
const _leaf = Color(0xffdce8c7);

class BirdCardPage extends StatelessWidget {
  const BirdCardPage({super.key, required this.bird, this.onFly});

  final BossKind bird;
  final VoidCallback? onFly;

  @override
  Widget build(BuildContext context) {
    final facts = [
      (Icons.park_outlined, 'কোথায় থাকে', bird.habitat),
      (Icons.grass, 'কী খায়', bird.diet),
      (Icons.search_rounded, 'চেনার উপায়', bird.fieldMark),
    ];
    return Scaffold(
      backgroundColor: _paper,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      if (onFly == null)
                        BackButton(color: _ink)
                      else
                        const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.auto_stories_outlined, color: _ink),
                        ),
                      Expanded(
                        child: Text(
                          onFly == null
                              ? 'পাখির বই'
                              : 'নতুন পাখির সঙ্গে পরিচয়',
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 1.5,
                          child: Image.asset(
                            bird.portrait,
                            semanticLabel: bird.birdName,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'এআই দিয়ে আঁকা ছবি',
                          textAlign: TextAlign.end,
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      ),
                      Semantics(
                        header: true,
                        child: Text(
                          bird.birdName,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 32,
                            height: 1.16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        'খেলার প্রহরী · ${bird.title}',
                        style: const TextStyle(color: _muted, fontSize: 15),
                      ),
                      const SizedBox(height: 10),
                      for (final (icon, label, fact) in facts)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 17,
                                backgroundColor: _leaf,
                                foregroundColor: _ink,
                                child: Icon(icon, size: 19),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      label,
                                      style: const TextStyle(
                                        color: _muted,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      fact,
                                      style: const TextStyle(
                                        color: _ink,
                                        fontSize: 18,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (onFly == null)
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text(
                            'তথ্যসূত্র',
                            style: TextStyle(color: _muted, fontSize: 15),
                          ),
                          children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                bird.scientificName,
                                style: const TextStyle(
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                              subtitle: Text(
                                bird.pdfPage == null
                                    ? bird.source.title
                                    : '${bird.source.title} · পিডিএফ পৃষ্ঠা ${banglaDigits(bird.pdfPage!)}',
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (onFly != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                    child: FilledButton.icon(
                      onPressed: onFly,
                      icon: const Icon(Icons.flight_takeoff_rounded),
                      style: FilledButton.styleFrom(
                        backgroundColor: _ink,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 50),
                      ),
                      label: const Text(
                        'এবার উড়ি',
                        style: TextStyle(fontSize: 19),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BirdBook extends StatelessWidget {
  const BirdBook({super.key, required this.discovered});
  final Set<String> discovered;

  @override
  Widget build(BuildContext context) {
    final birds = BossKind.values
        .where((b) => discovered.contains(b.id))
        .toList();
    return Scaffold(
      backgroundColor: _paper,
      appBar: AppBar(
        backgroundColor: _paper,
        foregroundColor: _ink,
        title: const Text('পাখির বই'),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: birds.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'উড়তে গিয়ে নতুন পাখির সঙ্গে দেখা হলে এখানে তার ছবি আর পরিচয় জমবে।',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _ink, fontSize: 20),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          'চেনা পাখি  ${banglaDigits(birds.length)}/${banglaDigits(BossKind.values.length)}',
                          style: const TextStyle(color: _muted, fontSize: 16),
                        ),
                      ),
                      for (final bird in birds)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 0,
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.asset(
                              bird.portrait,
                              width: 72,
                              height: 54,
                              fit: BoxFit.cover,
                              cacheWidth: 216,
                              excludeFromSemantics: true,
                            ),
                          ),
                          title: Text(
                            bird.birdName,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            bird.title,
                            style: const TextStyle(color: _muted),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: _muted,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => BirdCardPage(bird: bird),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
