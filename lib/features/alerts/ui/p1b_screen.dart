// P1b · In-app notification banner (the drop-in for
// lib/screens/phone_a/p1b.dart; same class names and constructors).
// Reference: design/reference/02-P1b.png. State of P4 (overlay); not a route.
//
// While the app is open there is no push notification: a banner shows at the
// top of the screen instead. No buttons: tap = open that session (the
// permission is answered there), ✕ or swipe up = close. More than one: the
// newest is the banner, the rest collapse into a "+1 more" pill (tap shows
// them all).
//
// [PhoneInAppBanners] is the mockup's fixed list over [PhoneBannerStack]
// (the same stack the live banners use, ui/phone_banners.dart);
// [P1bScreen] is the mockup picture: the Wave 2 build session with the
// banner on top.
//
// Owner: W6-A (alerts + banners; FEATURE_MAP wave 6 row owns P1b).

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart';
import '../../../screens/phone_a/mock_extra.dart';
import '../../../screens/phone_a/widgets/common.dart';
import '../../../ui/chat/chat.dart';
import '../../../ui/chrome/chrome.dart';
import 'phone_banners.dart';

class P1bScreen extends StatelessWidget {
  const P1bScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Material(
      color: PdColors.bg,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: pad.top),
              PdAppBar(
                onBack: () => phoneABack(context),
                title: Mock.wave2Build.title,
                badge: Mock.wave2Build.badge,
                chevron: PdTitleChevron.closed,
                subtitle: const [PdIcons.pc, Mock.sessionHeaderSub],
                actions: const [PdIconButton(PdIcons.folder), PdIconButton(PdIcons.more)],
              ),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  removeBottom: true,
                  child: const ChatList(items: Mock.chatShortWithTool),
                ),
              ),
              const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel),
              SizedBox(height: pad.bottom),
            ],
          ),
          Positioned.fill(
            child: PhoneInAppBanners(
              banners: const [Mock.toastP1b, PhoneAMock.releaseNotesFinished],
              moreLabel: Mock.toastMoreP1b,
              sessionIds: [Mock.projectModuleRevamp.id, Mock.releaseNotes.id],
            ),
          ),
        ],
      ),
    );
  }
}

/// A fixed list of phone banners (mock: P1b, the gallery). Closing the
/// newest shows the next; tapping the pill lists them all.
class PhoneInAppBanners extends StatefulWidget {
  const PhoneInAppBanners({
    super.key,
    required this.banners,
    required this.sessionIds,
    this.moreLabel,
  });

  /// Newest first.
  final List<InAppNotification> banners;

  /// Session opened by tapping each banner.
  final List<String> sessionIds;

  /// Pill text for the hidden ones ("+1 more · Release notes finished")
  /// while none was closed; built from the next banner's title otherwise.
  final String? moreLabel;

  @override
  State<PhoneInAppBanners> createState() => _PhoneInAppBannersState();
}

class _PhoneInAppBannersState extends State<PhoneInAppBanners> {
  final Set<int> _closed = {};

  @override
  Widget build(BuildContext context) {
    final open = [
      for (var i = 0; i < widget.banners.length; i++)
        if (!_closed.contains(i)) i,
    ];
    return PhoneBannerStack(
      items: [for (final i in open) PhoneBannerItem(id: i, notification: widget.banners[i])],
      moreLabel: _closed.isEmpty ? widget.moreLabel : null,
      onTap: (item) => phoneAPush(context, Routes.session(widget.sessionIds[item.id as int])),
      onClose: (item) => setState(() => _closed.add(item.id as int)),
    );
  }
}
