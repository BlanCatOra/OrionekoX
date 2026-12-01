/// 聊天中的网易云音乐「一起听」分享。链接由邀请方从网易云音乐提供。
class OxMusicInvitation {
  const OxMusicInvitation._(this.uri, this.room);

  final Uri uri;
  final ({String id, String inviter})? room;
  static const label = '网易云一起听';
  static const title = '一起听歌';
  static const source = '网易云音乐';
  static const _host = 'st.music.163.com';
  static const _paths = {
    '/listen-together/share/',
    '/listen-together/share/index.html',
  };
  static const _legacyHosts = {'music.163.com', 'y.music.163.com'};
  static final _url = RegExp(r'https://[^\s<>()「」“”。，、）]+');
  static final _roomId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _inviterId = RegExp(r'^[1-9][0-9]{0,19}$');

  static OxMusicInvitation? fromShare(String text) =>
      _findInvite(text)?.invitation;

  static String? encodeShare(String text) {
    final share = _findInvite(text);
    if (share == null) return null;
    final before = text.substring(0, share.match.start).trim();
    final after = text.substring(share.match.end).trim();
    final caption = [
      if (before.isNotEmpty) before,
      if (after.isNotEmpty && after != '(@网易云音乐)') after,
    ].join('\n');
    return composeMessage(caption, [share.invitation]);
  }

  static ({RegExpMatch match, OxMusicInvitation invitation})? _findInvite(
    String text,
  ) {
    if (text.length > 8000) return null;
    for (final match in _url.allMatches(text)) {
      final invitation = _parse(match.group(0)!);
      if (invitation != null) {
        return (match: match, invitation: invitation);
      }
    }
    return null;
  }

  static OxMusicInvitation? _parse(String link, {bool saved = false}) {
    if (link.length > 4096 ||
        link.contains('\\') ||
        link.contains(RegExp(r'[\x00-\x20\x7f]'))) {
      return null;
    }
    final uri = Uri.tryParse(link);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.authority.contains('@')) {
      return null;
    }
    if (uri.host == _host && _paths.contains(uri.path)) {
      final rooms = uri.queryParametersAll['roomId'];
      final inviters = uri.queryParametersAll['inviterId'];
      if (rooms?.length != 1 || inviters?.length != 1) return null;
      final id = rooms!.single;
      final inviter = inviters!.single;
      if (!_roomId.hasMatch(id) || !_inviterId.hasMatch(inviter)) return null;
      return OxMusicInvitation._(uri, (id: id, inviter: inviter));
    }
    if (saved &&
        _legacyHosts.contains(uri.host) &&
        uri.path.isNotEmpty &&
        uri.path != '/') {
      return OxMusicInvitation._(uri, null);
    }
    return null;
  }

  static ({String text, List<OxMusicInvitation> invitations}) splitMessage(
    String text,
  ) {
    if (!text.contains(label)) return (text: text, invitations: const []);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final invitations = <OxMusicInvitation>[];
    final body = <String>[];
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line == label && index + 1 < lines.length) {
        final link = lines[index + 1];
        final invite = _parse(link, saved: true);
        if (invite != null && invite.uri.toString() == link) {
          invitations.add(invite);
          index++;
          continue;
        }
      }
      body.add(line);
    }
    return invitations.isEmpty
        ? (text: text, invitations: const [])
        : (text: body.join('\n').trim(), invitations: invitations);
  }

  static String composeMessage(
    String text,
    Iterable<OxMusicInvitation> invitations,
  ) => [
    if (text.isNotEmpty) text,
    for (final invite in invitations) invite.message,
  ].join('\n\n');

  String get message => '$label\n$uri';
}
