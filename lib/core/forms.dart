import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'icons.dart';

import 'theme.dart';

/// Attente et erreur d'un formulaire.
mixin FormRunner<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<bool> run(Future<void> Function() action) async {
    if (busy) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/// Message d'erreur qui apparaît en secouant ; aucune place prise sinon.
class FormError extends StatelessWidget {
  const FormError(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: const Duration(milliseconds: 250),
        child: message == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: SafeLensColors.softRed, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      const AppIcon(Icons.error_outline_rounded, color: SafeLensColors.red, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(message!,
                              style: TextStyle(color: SafeLensColors.readable(SafeLensColors.red, on: SafeLensColors.softRed), fontWeight: FontWeight.w600))),
                    ]),
                  ),
                ).animate(key: ValueKey(message)).shake(hz: 3, offset: const Offset(6, 0)),
              ),
      );
}
