// P9 · Settings
// Owner: phone_c screen builder. Reference: design/reference/20-P9.png
// Route screen (see lib/app/router.dart). The live page (persisted prefs,
// permission card, battery link, themes, about) is W5-B's P9LiveScreen;
// in mock mode it draws the mockup exactly (goldens unchanged).

import 'package:flutter/widgets.dart';

import '../../features/settings/ui/p9_live.dart';

class P9Screen extends StatelessWidget {
  const P9Screen({super.key});

  @override
  Widget build(BuildContext context) => const P9LiveScreen();
}
