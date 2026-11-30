import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_legacy_groups.dart' show oxReadLegacyGroupAttachment;

class OxLegacyGroupHistory {
  const OxLegacyGroupHistory._({
    required this.id,
    required this.title,
    required this.members,
    required this.memberAgentIds,
    required this.sourceMessages,
    required this.updatedAt,
    required this.messages,
  });

  final String id, title;
  final List<String> members;
  final List<String> memberAgentIds;
  final List<Map<String, dynamic>> sourceMessages;
  final DateTime? updatedAt;
  final List<OxLegacyGroupMessage> messages;

  static List<OxLegacyGroupHistory> readAll(Object? data) {
    if (data is! List) return const [];
    final histories = <OxLegacyGroupHistory>[];
    final ids = <String>{};
    for (final value in data.whereType<Map<String, dynamic>>()) {
      final id = _text(value['id']);
      final number = int.tryParse(id);
      if (number == null ||
          number <= 0 ||
          number.toString() != id ||
          !ids.add(id)) {
        continue;
      }
      final title = _text(value['title']);
      final members = _objects(value['members']);
      final owners = {
        for (final member in members)
          if (member['sourceId'] is String && member['agentId'] is String)
            member['sourceId']: member['agentId'],
      };
      final source = List<Map<String, dynamic>>.unmodifiable(
        _objects(value['messages']).map(
          (row) => Map<String, dynamic>.unmodifiable({
            ...row,
            if (owners[row['senderSourceId']] case final String owner)
              'senderAgentId': owner,
          }),
        ),
      );
      histories.add(
        OxLegacyGroupHistory._(
          id: id,
          title: title.isNotEmpty ? title : '群聊 $id',
          members: List.unmodifiable([
            for (final member in members)
              if (_text(member['name']) case final name when name.isNotEmpty)
                name,
          ]),
          memberAgentIds: List.unmodifiable([
            for (final member in members)
              if (_text(member['agentId']) case final id when id.isNotEmpty) id,
          ]),
          sourceMessages: source,
          updatedAt: _legacyTime(value['updatedAtMs']),
          messages: List.unmodifiable(source.map(OxLegacyGroupMessage._)),
        ),
      );
    }
    histories.sort((a, b) {
      final byTime = (b.updatedAt?.millisecondsSinceEpoch ?? 0).compareTo(
        a.updatedAt?.millisecondsSinceEpoch ?? 0,
      );
      return byTime == 0 ? a.id.compareTo(b.id) : byTime;
    });
    return List.unmodifiable(histories);
  }

  bool matchesMetadata(RegExp query) =>
      query.hasMatch(title) || members.any(query.hasMatch);
}

class OxLegacyGroupMessage {
  OxLegacyGroupMessage._(Map<String, dynamic> raw)
    : id = _text(raw['id']),
      role = _text(raw['role']),
      sender = _text(raw['sender']),
      text = _text(raw['text']),
      state = _text(raw['state']),
      stateDetail = _text(raw['stateDetail']),
      memberStates = List.unmodifiable(_objects(raw['memberStates'])),
      createdAt = _legacyTime(raw['createdAtMs']),
      reply = _object(raw['reply']),
      tool = _object(raw['tool']),
      attachment = _object(raw['attachment']);

  final String id, role, sender, text, state, stateDetail;
  final DateTime? createdAt;
  final Map<String, dynamic>? reply, tool, attachment;
  final List<Map<String, dynamic>> memberStates;

  String get author => sender.isNotEmpty
      ? sender
      : switch (role) {
          'user' => '我',
          'system' => '系统',
          'tool' => '工具',
          _ => 'Agent',
        };

  String get attachmentName => _text(attachment?['name']);
  String get quoteText => _text(reply?['text']);
  String get quoteSender => _text(reply?['sender']);
  String get quoteId => _text(reply?['id']);
  String get toolName => _text(tool?['name']);
  String get toolState => _text(tool?['state']);
  String get toolText => _text(tool?['text']);

  bool matches(RegExp query) => [
    author,
    text,
    attachmentName,
    quoteText,
    quoteSender,
    toolName,
    toolText,
  ].any(query.hasMatch);

  Future<Uint8List?> previewAttachment(String statePath, String groupId) {
    final file = attachment;
    if (file == null) return Future.value();
    return oxReadLegacyGroupAttachment(
      files: File(statePath).parent,
      groupId: groupId,
      attachment: file,
    );
  }

  Future<bool> exportAttachment(String groupId) async {
    final file = attachment;
    if (file == null || file['fileName'] == null) return false;
    return await const MethodChannel('orionekox/file_picker')
            .invokeMethod<bool>('exportLegacyGroupAttachment', {
              'groupId': groupId,
              'name': file['name'],
              'fileName': file['fileName'],
              'bytes': file['bytes'],
              'sha256': file['sha256'],
              'mime': file['mime'],
            }) ??
        false;
  }
}

String _text(Object? value) => value is String ? value : '';

Map<String, dynamic>? _object(Object? raw) =>
    raw is Map<String, dynamic> ? Map.unmodifiable(raw) : null;

Iterable<Map<String, dynamic>> _objects(Object? raw) =>
    raw is List ? raw.whereType<Map<String, dynamic>>() : const [];

DateTime? _legacyTime(Object? raw) =>
    raw is int &&
        raw != 0 &&
        raw >= -8640000000000000 &&
        raw <= 8640000000000000
    ? DateTime.fromMillisecondsSinceEpoch(raw)
    : null;
