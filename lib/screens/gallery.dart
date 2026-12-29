// Debug gallery: lists every screen id; tapping one opens /gallery/<id>.
// Owner: foundation.

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../app/theme/tokens.dart';
import 'registry.dart';

class ScreenGallery extends StatelessWidget {
  const ScreenGallery({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PdColors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: PdSpace.s8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text('Screens', style: PdText.appBarTitle),
            ),
            for (final s in screenSpecs)
              InkWell(
                onTap: () => context.push('/gallery/${s.id}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(width: 48, child: Text(s.id, style: PdText.section)),
                      Expanded(child: Text(s.title, style: PdText.row)),
                      Text(s.group, style: PdText.small),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
