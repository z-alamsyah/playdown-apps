// P7 · Computer detail: Projects
// Owner: phone_c screen builder. Reference: design/reference/16-P7.png
// Route screen (see lib/app/router.dart).
//
// The page itself (app bar, tabs, Projects / Meters / Sessions) lives in
// widgets/computer_detail.dart and is shared with P7b.

import 'package:material_ui/material_ui.dart';

import 'widgets/computer_detail.dart';

class P7Screen extends StatelessWidget {
  const P7Screen({super.key, this.computerId = 'macbook'});

  final String computerId;

  @override
  Widget build(BuildContext context) => ComputerDetail(computerId: computerId);
}
