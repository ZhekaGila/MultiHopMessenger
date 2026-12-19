import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Retains the first Flutter error, which can precede a framework assertion.
class DebugErrorReport {
  static final report = ValueNotifier<String?>(null);
  static bool _installed = false;
  static bool _captured = false;

  static void install() {
    if (!kDebugMode || _installed) return;
    _installed = true;
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      if (_captured) return;
      _captured = true;
      final text = '${details.exceptionAsString()}\n\n${details.stack ?? ''}';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        report.value = text;
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    };
  }
}

class DebugErrorOverlay extends StatelessWidget {
  const DebugErrorOverlay({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return child;
    return ValueListenableBuilder<String?>(
      valueListenable: DebugErrorReport.report,
      child: child,
      builder: (context, report, app) {
        return Stack(
          children: [
            app!,
            if (report != null)
              Positioned.fill(
                child: Material(
                  color: Colors.white,
                  child: SafeArea(
                    child: Column(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Flutter debug error',
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () => Clipboard.setData(
                                ClipboardData(text: report),
                              ),
                              child: const Text('Copy error'),
                            ),
                            TextButton(
                              onPressed: () =>
                                  DebugErrorReport.report.value = null,
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(12),
                            child: SelectableText(
                              report,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
