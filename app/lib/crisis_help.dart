import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Buttons that open the phone's dialer or messages with the number filled in.
class CrisisButtons extends StatelessWidget {
  const CrisisButtons({super.key});

  Future<void> _open(BuildContext context, Uri uri) async {
    var opened = false;
    try {
      opened = await launchUrl(uri);
    } on PlatformException catch (e) {
      debugPrint('crisis button failed: ${e.code}');
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open your phone app. Please dial ${uri.path}.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget button(String label, IconData icon, Uri uri) => FilledButton.tonalIcon(
        onPressed: () => _open(context, uri), icon: Icon(icon), label: Text(label));
    return Wrap(spacing: 8, runSpacing: 4, children: [
      button('Call 988', Icons.call, Uri(scheme: 'tel', path: '988')),
      button('Text 988', Icons.sms, Uri(scheme: 'sms', path: '988')),
      button('Call 911', Icons.emergency, Uri(scheme: 'tel', path: '911')),
      button('SAMHSA helpline', Icons.support_agent, Uri(scheme: 'tel', path: '1-800-662-4357')),
    ]);
  }
}

const crisisHelpText =
    'Call or text 988, the Suicide and Crisis Lifeline. Free, confidential, 24/7. '
    'If you might act on urges to hurt yourself, or somebody may have overdosed, call 911.\n\n'
    'The SAMHSA helpline, 1-800-662-4357, finds treatment and support near you. Free, 24/7.\n\n'
    'Second Chance is a peer companion, not a therapist, sponsor, or medical professional.';

Future<void> showCrisisHelp(BuildContext context,
        {String title = 'You are not alone', String text = crisisHelpText}) =>
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(text), const SizedBox(height: 12), const CrisisButtons()]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
