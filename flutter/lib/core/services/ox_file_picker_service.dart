import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart';

import 'attachments/ox_attachment_bytes.dart';

enum OxPickOutcome {
  selected,
  cancelled,
  permissionDenied,
  overSizeLimit,
  error,
}

class OxPickedFile {
  const OxPickedFile({
    required this.path,
    required this.name,
    required this.sizeBytes,
    this.mime = '',
    this.releaseAfterRead,
  });

  final String path;
  final String name;
  final int sizeBytes;
  final String mime;

  /// 平台提供私有临时副本时，在读取结束后释放它。
  final Future<void> Function()? releaseAfterRead;

  Future<String> fingerprint() async {
    try {
      return await readAttachmentDigest(
        path: path,
        expectedBytes: sizeBytes,
        checkSize: (size) {
          if (size > OxFilePickerService.maxAttachmentBytes) {
            throw const FormatException('所选文件超过 16 MiB。');
          }
        },
      );
    } on FormatException catch (e) {
      throw FormatException('「$name」${e.message}');
    } on FileSystemException {
      throw FormatException('无法读取「$name」，请重新选择。');
    }
  }

  Future<String> readUtf8() async {
    var bytesRead = 0;
    final chunks = File(path).openRead().map((chunk) {
      bytesRead += chunk.length;
      if (bytesRead > OxFilePickerService.maxAttachmentBytes) {
        throw const FormatException('所选文件超过 16 MiB 上限。');
      }
      return chunk;
    });
    return utf8.decoder.bind(chunks).join();
  }
}

class OxFilePickResult {
  const OxFilePickResult({
    required this.outcome,
    this.files = const <OxPickedFile>[],
    this.message,
  });

  final OxPickOutcome outcome;
  final List<OxPickedFile> files;
  final String? message;
}

/// 平台文件选择器桥接：Android 通过 MethodChannel 调用 SAF，Linux 通过桌面选择器，
/// 统一校验单文件大小上限（默认 16 MiB）与取消/无权限状态。
class OxFilePickerService {
  OxFilePickerService({bool? useDesktopPicker, bool chatAttachment = false})
    : _useDesktopPicker = useDesktopPicker ?? Platform.isLinux,
      _chatAttachment = chatAttachment;

  final bool _chatAttachment;
  bool get _androidPicker =>
      !_useDesktopPicker && defaultTargetPlatform == TargetPlatform.android;

  /// Linux 旧版宿主可用外部桌面选择器。无图形环境的调用方可关闭它。
  final bool _useDesktopPicker;

  static const MethodChannel _channel = MethodChannel('orionekox/file_picker');
  static const int maxAttachmentBytes = 16 * 1024 * 1024;

  static const _archiveExtensions = ['zip'];

  static String _zenityFilter(String label, List<String> extensions) {
    final patterns = extensions.map((ext) {
      final suffix = ext.replaceAllMapped(RegExp('[a-zA-Z]'), (match) {
        final letter = match[0]!;
        return '[${letter.toLowerCase()}${letter.toUpperCase()}]';
      });
      return '*.$suffix';
    });
    return '--file-filter=$label | ${patterns.join(' ')}';
  }

  @visibleForTesting
  static final archiveFilter = _zenityFilter('ZIP', _archiveExtensions);

  @visibleForTesting
  static final imageFilter = _zenityFilter('Images', [
    'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp',
  ]);

  /// 让归档读取器直接打开用户选中的本机路径，大型模型按自身的校验规则读取。
  static Future<String?> pickDesktopArchive({bool directory = false}) async {
    try {
      final paths = await _channel.invokeListMethod<String>(
        directory ? 'pickDirectory' : 'pickFiles',
        directory ? null : {'allowMultiple': false, 'extensions': _archiveExtensions},
      );
      return paths?.singleOrNull;
    } on MissingPluginException {
      final choice = await Process.run('zenity', [
        '--file-selection',
        if (directory) '--directory' else archiveFilter,
      ]);
      if (choice.exitCode == 1) return null;
      if (choice.exitCode != 0) throw const FormatException('无法打开系统文件选择器。');
      final path = (choice.stdout as String).replaceFirst(RegExp(r'\r?\n$'), '');
      return path.isEmpty ? null : path;
    }
  }

  Future<OxFilePickResult> pickWallpaperSource() =>
      _useDesktopPicker ? pickImages() : _pickImages(wallpaper: true);

  Future<OxFilePickResult> pickImages({
    bool allowMultiple = false,
    bool avatar = false,
  }) => _pickImages(allowMultiple: allowMultiple, avatar: avatar);

  Future<OxFilePickResult> capturePhoto() async {
    try {
      final paths = await _channel.invokeListMethod<String>('capturePhoto');
      return paths == null || paths.isEmpty
          ? const OxFilePickResult(outcome: OxPickOutcome.cancelled)
          : _validatePaths(paths);
    } on PlatformException catch (error) {
      return OxFilePickResult(
        outcome: error.code == 'FILE_TOO_LARGE' ? OxPickOutcome.overSizeLimit : OxPickOutcome.error,
        message: error.message ?? '无法读取拍摄的照片。',
      );
    } on MissingPluginException {
      return const OxFilePickResult(outcome: OxPickOutcome.error, message: '当前设备无法打开相机。');
    }
  }

  Future<OxFilePickResult> _pickImages({
    bool allowMultiple = false,
    bool avatar = false,
    bool wallpaper = false,
  }) async {
    try {
      List<String>? paths;
      String? displayName;
      try {
        if (wallpaper) {
          final selected = await _channel.invokeMapMethod<String, String>(
            'pickWallpaper',
          );
          if (selected != null) {
            final path = selected['path'];
            if (path == null || path.isEmpty) {
              throw const FormatException('系统相册未返回图片。');
            }
            paths = [path];
            displayName = selected['name'];
          }
        } else {
          paths = await _channel.invokeListMethod<String>(
            'pickImages',
            <String, dynamic>{
              'allowMultiple': allowMultiple,
              if (avatar && !_useDesktopPicker) 'avatar': true,
              if (_androidPicker && _chatAttachment && !avatar && !wallpaper)
                'chatAttachment': true,
            },
          );
        }
      } on MissingPluginException {
        if (wallpaper && !Platform.isAndroid) return await pickImages();
        if (!_useDesktopPicker) rethrow;
        final result = await Process.run('zenity', <String>[
          '--file-selection',
          if (allowMultiple) '--multiple',
          imageFilter,
          if (allowMultiple) '--separator=|',
        ]);
        if (result.exitCode == 1) {
          return const OxFilePickResult(outcome: OxPickOutcome.cancelled);
        }
        if (result.exitCode != 0) {
          return const OxFilePickResult(
            outcome: OxPickOutcome.error,
            message: '系统图片选择器无法打开。',
          );
        }
        final raw = (result.stdout as String).replaceFirst(RegExp(r'\n$'), '');
        paths = raw.isEmpty
            ? const []
            : allowMultiple
            ? raw.split('|')
            : [raw];
      }
      if (paths == null || paths.isEmpty) {
        return const OxFilePickResult(outcome: OxPickOutcome.cancelled);
      }
      final release = wallpaper ? _releasePhotoCopy : releaseAvatarSource;
      final checked = _validatePaths(
        paths,
        displayName: displayName,
        releaseAfterRead: wallpaper ? release : null,
      );
      if (checked.outcome != OxPickOutcome.selected) {
        if (wallpaper || avatar) {
          for (final path in paths) {
            await release(path);
          }
        } else {
          await releaseAttachmentCopies(paths);
        }
      }
      return checked;
    } on PlatformException catch (e) {
      return _selectionError(e);
    } on MissingPluginException {
      return _unavailable;
    } on ProcessException {
      return _unavailable;
    } on FormatException catch (error) {
      return OxFilePickResult(outcome: OxPickOutcome.error, message: error.message);
    }
  }

  Future<void> releaseAvatarSource(String path) async {
    if (_useDesktopPicker || !Platform.isAndroid) return;
    await _releasePhotoCopy(path);
  }

  /// 释放未接管的 Android 选件副本，桌面选择器返回的路径由用户保管。
  Future<void> releaseAttachmentCopies(List<String> paths) async {
    if (_useDesktopPicker ||
        defaultTargetPlatform != TargetPlatform.android ||
        paths.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('releaseAttachmentCopies', {'paths': paths});
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _releasePhotoCopy(String path) async {
    try {
      await _channel.invokeMethod<void>('releaseAvatarSource', {'path': path});
    } on PlatformException {
      // Android 下次启动时会清理仍在临时目录中的原图。
    } on MissingPluginException {
      return;
    }
  }

  Future<OxFilePickResult> pickFiles({bool allowMultiple = true}) async {
    try {
      List<String> paths;
      final types = <String, String>{};
      try {
        final response = await _channel.invokeListMethod<Object?>(
          'pickFiles',
          {
            'allowMultiple': allowMultiple,
            if (_androidPicker) 'includeMime': true,
            if (_androidPicker && _chatAttachment) 'chatAttachment': true,
          },
        );
        paths = [];
        for (final item in response ?? const []) {
          if (item is String) {
            paths.add(item);
          } else if (item is Map && item['path'] is String) {
            final path = item['path'] as String;
            paths.add(path);
            final mime = item['mime'];
            if (mime is String) types[path] = mime.trim().toLowerCase();
          } else {
            await releaseAttachmentCopies(paths);
            return const OxFilePickResult(
              outcome: OxPickOutcome.error,
              message: '未能读取所选文件，请重新选择。',
            );
          }
        }
      } on MissingPluginException {
        if (!_useDesktopPicker) rethrow;
        final result = await Process.run('zenity', <String>[
          '--file-selection',
          if (allowMultiple) '--multiple',
          if (allowMultiple) '--separator=|',
        ]);
        if (result.exitCode == 1) {
          return const OxFilePickResult(outcome: OxPickOutcome.cancelled);
        }
        if (result.exitCode != 0) {
          return const OxFilePickResult(
            outcome: OxPickOutcome.error,
            message: '系统文件选择器无法打开。',
          );
        }
        final raw = (result.stdout as String).replaceFirst(RegExp(r'\n$'), '');
        paths = raw.isEmpty
            ? const []
            : allowMultiple
            ? raw.split('|')
            : [raw];
      }
      if (paths.isEmpty) {
        return const OxFilePickResult(outcome: OxPickOutcome.cancelled);
      }
      final checked = _validatePaths(paths, types: types);
      if (checked.outcome != OxPickOutcome.selected) {
        await releaseAttachmentCopies(paths);
      }
      return checked;
    } on PlatformException catch (e) {
      return _selectionError(e);
    } on MissingPluginException {
      return _unavailable;
    } on ProcessException {
      return _unavailable;
    }
  }

  static const _unavailable = OxFilePickResult(
    outcome: OxPickOutcome.error,
    message: '系统文件选择器无法打开。',
  );

  static OxFilePickResult _selectionError(PlatformException error) {
    final details = error.details;
    final name = details is Map ? details['name'] : null;
    final file = name is String && name.isNotEmpty
        ? '「${name.split(Platform.pathSeparator).last}」'
        : '所选文件';
    return switch (error.code) {
      'FILE_TOO_LARGE' => OxFilePickResult(
        outcome: OxPickOutcome.overSizeLimit,
        message: '$file超过 16 MiB 上限。',
      ),
      'PERMISSION_DENIED' => OxFilePickResult(
        outcome: OxPickOutcome.permissionDenied,
        message: '无法读取$file，请检查原文件的访问权限后重选。',
      ),
      'PICKER_UNAVAILABLE' => _unavailable,
      'ALREADY_PICKING' => const OxFilePickResult(
        outcome: OxPickOutcome.error,
        message: '请先完成当前选择。',
      ),
      _ => OxFilePickResult(
        outcome: OxPickOutcome.error,
        message: '无法读取$file，请重新选择。',
      ),
    };
  }

  OxFilePickResult _validatePaths(
    List<String> paths, {
    String? displayName,
    Map<String, String> types = const {},
    Future<void> Function(String)? releaseAfterRead,
  }) {
    final picked = <OxPickedFile>[];
    for (final p in paths) {
      final name = displayName ?? p.split(Platform.pathSeparator).last;
      final stat = File(p).statSync();
      if (stat.type != FileSystemEntityType.file) {
        return OxFilePickResult(
          outcome: OxPickOutcome.error,
          message: '无法读取「$name」，请重新选择。',
        );
      }
      final size = stat.size;
      if (size > maxAttachmentBytes) {
        return OxFilePickResult(
          outcome: OxPickOutcome.overSizeLimit,
          message: '${p.split(Platform.pathSeparator).last} 超过 16 MiB 上限。',
        );
      }
      picked.add(
        OxPickedFile(
          path: p,
          name: name,
          mime: types[p] ?? '',
          releaseAfterRead: releaseAfterRead == null
              ? null
              : () => releaseAfterRead(p),
          sizeBytes: size,
        ),
      );
    }
    return OxFilePickResult(outcome: OxPickOutcome.selected, files: picked);
  }
}
