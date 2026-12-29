import 'package:flutter/material.dart';

import 'natural_voice.dart';
import 'theme.dart';

/// Shows how the natural voice is coming along, and gets it when asked.
/// Takes no room once it is ready, unless [showReady] is set.
class NaturalVoiceCard extends StatelessWidget {
  final bool showReady;
  const NaturalVoiceCard({super.key, this.showReady = false});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([NaturalVoice.ready, NaturalVoice.progress, NaturalVoice.problem]),
        builder: (context, _) {
          final progress = NaturalVoice.progress.value;
          final problem = NaturalVoice.problem.value;
          if (NaturalVoice.ready.value && !showReady && problem == null) return const SizedBox.shrink();
          final String title;
          final String text;
          if (NaturalVoice.ready.value) {
            title = 'Natural voice is on';
            text = problem ?? 'It runs on this phone, free and offline.';
          } else if (progress != null) {
            title = 'Getting the natural voice';
            text = progress < 0.9 ? '${(progress / 0.9 * 100).round()}% downloaded. You can talk meanwhile.' : 'Unpacking. Almost there.';
          } else {
            title = 'Your coach sounds like a robot for now';
            text = problem ?? 'Get the natural voice once, about 129 MB. Then it is free and offline forever.';
          }
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: headingStyle),
                Text(text),
                if (progress != null) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: progress),
                ] else if (!NaturalVoice.ready.value) ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: NaturalVoice.download,
                    icon: const Icon(Icons.download),
                    label: const Text('Download natural voice'),
                  ),
                ],
              ]),
            ),
          );
        },
      );
}
