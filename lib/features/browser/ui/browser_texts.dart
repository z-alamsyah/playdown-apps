// Texts of the browser (the design does not draw it, D-3).

import '../data/tunnel.dart';

abstract final class BrowserTexts {
  static const title = 'Browser';
  static const back = 'Page back';
  static const hint = 'Search or type an address';
  static const closeAll = 'Close all tabs';
  static const newTab = 'New tab';
  static const tabs = 'Tabs';
  static const forward = 'Forward';
  static const reload = 'Reload';
  static const copyLink = 'Copy link';
  static const copied = 'Link copied';
  static const copyPath = 'Copy path';
  static const copiedPath = 'Path copied';
  static const clear = 'Clear cookies and data';
  static const clearTitle = 'Clear cookies and data?';
  static const clearBody = 'You will be signed out of every site opened here, for every computer.';
  static const clearDo = 'Clear';
  static const cancel = 'Cancel';
  static const ok = 'OK';
  static const tryAgain = 'Try again';
  static const tryHttp = 'Try http://';

  static String blankTitle(String computer) => "Browse on $computer's network";
  static String blankBody(String computer) =>
      'Pages load over the network $computer is on, whatever that is. "localhost" is that computer.';

  static const unsupportedTitle = "This phone can't do that";
  static const unsupportedBody =
      'Pages have to go through the computer. That needs iOS 17, or on Android a current version of Android System WebView.';
  static const failedTitle = "The browser didn't start";
  static const oldTitle = 'Update the companion';
  static String oldBody(String computer) =>
      'playdown-remote on $computer is too old for the browser. Update it there, then open this again.';
  static const viewOnlyTitle = 'This device can only look';
  static const viewOnlyBody =
      'The browser needs full access. Change it on the computer: Settings ▸ Devices.';

  static const problemTitle = "Can't open this page";

  /// What went wrong between the computer and [host].
  static String problem(TunnelFailure why, String host, String computer) => switch (why) {
    TunnelFailure.offline => '$computer is not connected.',
    TunnelFailure.old => oldBody(computer),
    TunnelFailure.group => 'The browser cannot reach $computer through its group yet. Its files open as usual.',
    TunnelFailure.viewOnly => viewOnlyBody,
    TunnelFailure.notPaired => '$computer no longer lists this device.',
    TunnelFailure.noSuchName => "$computer can't find $host. Check the address.",
    TunnelFailure.refused => '$host refused the connection from $computer.',
    TunnelFailure.timeout => '$host did not answer $computer.',
    TunnelFailure.proxyPassword => "The proxy $computer uses asks for a password, which isn't supported yet.",
    TunnelFailure.busy => 'Too many connections are open. Close a tab and try again.',
  };

  /// What the WebView itself said about [host]. Android gives a Chromium
  /// code (`net::ERR_UNSAFE_PORT`), iOS a sentence, which is shown as is.
  static String pageFailed(String message, String host, String computer) {
    final code = RegExp(r'(?:net::)?ERR_[A-Z0-9_]+').firstMatch(message)?[0];
    if (code == null) return message.trim().isEmpty ? "$host didn't open." : '$host\n${message.trim()}';
    final c = code.replaceFirst('net::', '');
    bool any(List<String> codes) => codes.contains(c);
    if (c == 'ERR_UNSAFE_PORT') {
      return "Browsers don't open $host: that port belongs to another kind of service.";
    }
    if (c.startsWith('ERR_SSL_') || c == 'ERR_BAD_SSL_CLIENT_AUTH_CERT') {
      return "$host didn't answer with a secure connection. It may only speak http://.";
    }
    if (c.startsWith('ERR_CERT_')) return "$host's certificate is not good, so it was not opened.";
    if (any(['ERR_NAME_NOT_RESOLVED', 'ERR_NAME_RESOLUTION_FAILED'])) {
      return "$computer can't find $host. Check the address.";
    }
    if (c == 'ERR_CONNECTION_REFUSED') return '$host refused the connection from $computer.';
    if (any(['ERR_CONNECTION_TIMED_OUT', 'ERR_TIMED_OUT'])) return '$host did not answer $computer.';
    if (any(['ERR_CONNECTION_RESET', 'ERR_CONNECTION_CLOSED', 'ERR_CONNECTION_ABORTED', 'ERR_EMPTY_RESPONSE'])) {
      return '$host closed the connection without an answer.';
    }
    if (c == 'ERR_TOO_MANY_REDIRECTS') return '$host keeps sending the page elsewhere, without end.';
    if (any(['ERR_INVALID_RESPONSE', 'ERR_INVALID_HTTP_RESPONSE', 'ERR_CONTENT_DECODING_FAILED']) ||
        c.startsWith('ERR_RESPONSE_HEADERS_')) {
      return "$host sent an answer the browser can't read.";
    }
    if (any(['ERR_INVALID_URL', 'ERR_ADDRESS_INVALID', 'ERR_UNKNOWN_URL_SCHEME', 'ERR_DISALLOWED_URL_SCHEME'])) {
      return "That address isn't valid.";
    }
    if (c.startsWith('ERR_PROXY_') || c == 'ERR_TUNNEL_CONNECTION_FAILED') {
      return 'The connection through $computer failed. Try again.';
    }
    if (c.startsWith('ERR_BLOCKED_BY_')) return "$host doesn't let this page be shown here.";
    if (any(['ERR_INTERNET_DISCONNECTED', 'ERR_NETWORK_CHANGED', 'ERR_ADDRESS_UNREACHABLE'])) {
      return 'The network changed or went away. Try again.';
    }
    return "$host didn't open ($code).";
  }

  static String certTitle(String host) => "Can't trust $host";
  static String certBody(String why) =>
      '${why.isEmpty ? 'Its certificate is not trusted by this phone.' : why} '
      'Company sites often use a certificate of their own. Open it only if you know this site.';
  static const certOpen = 'Open anyway';

  static String passwordTitle(String host) => 'Sign in to $host';
  static const userField = 'User name';
  static const passwordField = 'Password';
  static const signIn = 'Sign in';
  static String says(String host) => '$host says';
}
