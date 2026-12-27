// What the person typed in the address bar → where to go.

import 'dart:io' show InternetAddress;

/// The page for [typed]: an address, or a web search. Null when there is
/// nothing to open.
///
/// Names get `https://`. `localhost`, IP addresses, names without a dot
/// (`jira/`, `nas:8080`) and names of the local network (`mac.local:7499`) get
/// `http://`: such servers seldom have a certificate. One word alone is a
/// search, as in every browser; `jira/` opens the host. Words after an address
/// (`https://a.com some words`) are a search too: a host has no spaces.
Uri? addressOf(String typed) {
  final t = typed.trim();
  if (t.isEmpty) return null;
  final scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]*)').firstMatch(t);
  if (scheme != null) {
    if (scheme[2]!.contains(RegExp(r'\s'))) return _search(t);
    final u = Uri.tryParse(t);
    return u != null && isWebPage(u) ? u : null;
  }
  if (!t.contains(RegExp(r'\s'))) {
    final m = RegExp(r'^(\[[0-9A-Fa-f:.]+\]|[^/?#:@\[\]]+)(:\d{1,5})?([/?#].*)?$').firstMatch(t);
    if (m != null) {
      final host = m[1]!;
      final bare = host.replaceAll(RegExp(r'[\[\]]'), '');
      final ip = InternetAddress.tryParse(bare) != null;
      final dotted = RegExp(r'^[^.]+(\.[^.]+)+\.?$').hasMatch(host);
      if (ip || dotted || host == 'localhost' || m[2] != null || m[3] != null) {
        final name = host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
        final secure = dotted && !ip && !name.endsWith('.localhost') && !name.endsWith('.local');
        final u = Uri.tryParse('${secure ? 'https' : 'http'}://$t');
        if (u != null && isWebPage(u)) return u;
      }
    }
  }
  return _search(t);
}

Uri _search(String t) => Uri.https('www.google.com', '/search', {'q': t});

/// [title] as a tab shows it: '' when there is none. A WebView gives the
/// address as the title of a page whose own title it has not read (yet).
String pageTitle(String? title) {
  final t = title?.trim() ?? '';
  if (t.isEmpty || t == 'about:blank') return '';
  final u = t.contains(RegExp(r'\s')) ? null : Uri.tryParse(t);
  return u != null && isWebPage(u) ? '' : t;
}

/// A page the browser opens itself.
bool isWebPage(Uri u) => (u.isScheme('http') || u.isScheme('https')) && u.host.isNotEmpty;

/// Something for another app on the phone, which a page may ask for.
bool isForAnotherApp(Uri u) => u.isScheme('mailto') || u.isScheme('tel') || u.isScheme('sms');

/// The hosts of files opened as pages (file_site.dart).
const fileHostEnd = '.files.playdown.internal';

bool isFileAddress(Uri u) => u.isScheme('http') && u.host.toLowerCase().endsWith(fileHostEnd);

/// "jira.corp" for the bar: the host, with a port that is not the usual one;
/// a file's name.
String hostLabel(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return url;
  if (isFileAddress(u)) {
    final name = u.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
    return name ?? 'index.html';
  }
  final host = u.host.startsWith('www.') ? u.host.substring(4) : u.host;
  return u.hasPort && u.port != (u.isScheme('https') ? 443 : 80) ? '$host:${u.port}' : host;
}
