import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import '../providers/providers.dart';
import '../providers/theme_provider.dart';

/// Where "Install your own" leads.
final demoInstallUri = Uri.parse('https://brottuetchen.github.io/familienhub/getting-started/');

/// A bar above the app that says this is a demo, starts it over and leads to the installation guide.
class DemoFrame extends ConsumerWidget {
  final Widget child;
  final VoidCallback onRestart;

  const DemoFrame({super.key, required this.child, required this.onRestart});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(languageChoiceProvider);
    // The demo data exists in both languages: read everything again after a switch
    ref.listen(languageChoiceProvider, (_, __) => ref.read(sessionScopeProvider.notifier).state++);
    final texts = lookupAppLocalizations(Locale(resolveLanguage(choice)));
    final media = MediaQuery.of(context);
    const style = TextStyle(color: Color(0xFFF4F1EA), fontSize: 13, fontFamily: 'Roboto', decoration: TextDecoration.none);

    Widget action(Key key, String label, VoidCallback onTap) => Semantics(
          button: true,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(label, style: style.copyWith(fontWeight: FontWeight.w700, decoration: TextDecoration.underline)),
              ),
            ),
          ),
        );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF1F4E4A),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, media.padding.top + 2, 16, 2),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 20,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(texts.demoBanner, style: style, textAlign: TextAlign.center),
                  ),
                  action(const Key('demo-restart'), texts.demoRestart, onRestart),
                  action(const Key('demo-install'), texts.demoInstall,
                      () => launchUrl(demoInstallUri, mode: LaunchMode.externalApplication)),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => MediaQuery(
                  data: media.removePadding(removeTop: true).copyWith(size: box.biggest),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
