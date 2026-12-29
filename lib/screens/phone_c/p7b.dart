// P7b · Computer detail: Meters
// Owner: phone_c screen builder. Reference: design/reference/17-P7b.png
// State of P7 (Meters tab); also reached with /computers/:cid?tab=meters.
//
// The page itself lives in widgets/computer_detail.dart (shared with P7).

import 'package:material_ui/material_ui.dart';

import 'widgets/computer_detail.dart';

class P7bScreen extends StatelessWidget {
  const P7bScreen({super.key, this.computerId = 'macbook'});

  final String computerId;

  @override
  Widget build(BuildContext context) =>
      ComputerDetail(computerId: computerId, initialTab: 1);
}
