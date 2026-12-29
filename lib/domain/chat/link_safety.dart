/// Why a link or file name deserves a second look.
enum LinkRisk {
  /// A link shortener hides where the link goes.
  shortener,

  /// The address is a bare IP number, not a name.
  ipAddress,

  /// A look-alike (internationalised) domain name.
  lookalikeDomain,

  /// `https://trusted.com@evil.com`: the part before @ is not the site.
  hiddenHost,

  /// The link points straight at a program or installer.
  programFile,
}

/// A warning for one link.
final class LinkWarning {
  const LinkWarning(this.url, this.risk);
  final String url;
  final LinkRisk risk;

  @override
  bool operator ==(Object other) =>
      other is LinkWarning && other.url == url && other.risk == risk;

  @override
  int get hashCode => Object.hash(url, risk);
}

/// Simple local rules. They only raise a warning that the user can ignore;
/// they cannot say a link is safe, and nothing is sent anywhere.
abstract final class LinkSafety {
  static const shorteners = {
    'bit.ly',
    'tinyurl.com',
    't.co',
    'goo.gl',
    'is.gd',
    'cutt.ly',
    'rebrand.ly',
    'ow.ly',
    'shorturl.at',
    't.ly',
    'rb.gy',
    'buff.ly',
  };

  /// Files that run code when opened.
  static const programExtensions = {
    'apk',
    'exe',
    'msi',
    'scr',
    'bat',
    'cmd',
    'com',
    'vbs',
    'ps1',
    'jar',
    'lnk',
    'dll',
    'js',
    'hta',
    'reg',
    'pif',
    'appx',
    'msix',
  };

  static final _url = RegExp(
    r'(?:https?://|www\.)[^\s<>"]+',
    caseSensitive: false,
  );
  static final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  /// Links found in [text] that match a rule, one warning per link.
  static List<LinkWarning> check(String text) {
    final out = <LinkWarning>[];
    for (final m in _url.allMatches(text)) {
      var raw = m.group(0)!;
      raw = raw.replaceAll(RegExp(r'[.,;:!?)\]]+$'), '');
      final uri = Uri.tryParse(
        raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw,
      );
      if (uri == null || uri.host.isEmpty) continue;
      final host = uri.host.toLowerCase();
      LinkRisk? risk;
      if (uri.userInfo.isNotEmpty) {
        risk = LinkRisk.hiddenHost;
      } else if (_ipv4.hasMatch(host)) {
        risk = LinkRisk.ipAddress;
      } else if (host.split('.').any((l) => l.startsWith('xn--'))) {
        risk = LinkRisk.lookalikeDomain;
      } else if (shorteners.contains(host.replaceFirst('www.', ''))) {
        risk = LinkRisk.shortener;
      } else if (riskyFileName(
        uri.pathSegments.isEmpty ? '' : uri.pathSegments.last,
      )) {
        risk = LinkRisk.programFile;
      }
      if (risk != null) out.add(LinkWarning(raw, risk));
    }
    return out;
  }

  /// True for names of programs and for "double extension" tricks such as
  /// `invoice.pdf.exe`.
  static bool riskyFileName(String name) {
    final lower = name.toLowerCase().trim();
    final dot = lower.lastIndexOf('.');
    if (dot <= 0 || dot == lower.length - 1) return false;
    return programExtensions.contains(lower.substring(dot + 1));
  }
}
