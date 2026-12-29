// Placeholder body used by screen stubs until a builder replaces them.
// Owner: foundation.

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../app/theme/tokens.dart';

class ScreenPlaceholder extends StatelessWidget {
  const ScreenPlaceholder({super.key, required this.id, required this.title});

  final String id;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PdColors.bg,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(id, style: PdText.ringValue.copyWith(color: PdColors.primary)),
              const SizedBox(height: PdSpace.s8),
              Text(title, style: PdText.row, textAlign: TextAlign.center),
              const SizedBox(height: PdSpace.s4),
              Text('placeholder', style: PdText.small),
              const SizedBox(height: PdSpace.s16),
              TextButton(
                onPressed: () => GoRouter.maybeOf(context)?.push('/gallery'),
                child: Text('All screens', style: PdText.button),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
