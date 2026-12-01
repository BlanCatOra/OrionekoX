/// 聊天中的网易云音乐「一起听」分享。链接由邀请方从网易云音乐提供。
class OxMusicInvitation {
  const OxMusicInvitation._(this.uri);

  final Uri uri;
  static const label = '网易云一起听';
  static const _hosts = {'music.163.com', 'y.music.163.com'};
  static final _url = RegExp(r'https://[^\s<>「」“”。，、]+');

  static OxMusicInvitation? fromShare(String text) {
    final trimmed = text.trim();
    if (trimmed.length > 4096) return null;
    for (final match in _url.allMatches(trimmed)) {
      final link = match.group(0)!;
      if (link.contains('\\') || link.contains(RegExp(r'[\x00-\x1f\x7f]')))
        continue;
      final uri = Uri.tryParse(link);
      if (uri != null &&
          uri.scheme == 'https' &&
          _hosts.contains(uri.host) &&
          uri.port == 443 &&
          uri.userInfo.isEmpty &&
          uri.path != '/' &&
          uri.path.isNotEmpty) {
        return OxMusicInvitation._(uri);
      }
    }
    return null;
  }

  static ({String text, List<OxMusicInvitation> invitations}) splitMessage(
    String text,
  ) {
    if (!text.contains('$label\n')) return (text: text, invitations: const []);
    final lines = text.split('\n');
    final invitations = <OxMusicInvitation>[];
    final body = <String>[];
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line == label && index + 1 < lines.length) {
        final link = lines[index + 1];
        final invite = fromShare(link);
        if (invite != null && invite.uri.toString() == link) {
          invitations.add(invite);
          index++;
          continue;
        }
      }
      body.add(line);
    }
    return (text: body.join('\n').trim(), invitations: invitations);
  }

  String get message => '$label\n$uri';
}
