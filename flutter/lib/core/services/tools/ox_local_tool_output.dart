import 'dart:typed_data';

import 'ox_memory_tool_sources.dart';

/// 当前轮次使用的图像结果。字节由工具调用持有，聊天记录只保存文字摘要。
class OxToolImage {
  const OxToolImage({
    required this.bytes,
    required this.mime,
    required this.stillAuthorized,
    this.traceSummary,
  });

  final Uint8List bytes;
  final String mime;
  final Future<bool> Function() stillAuthorized;
  final String? traceSummary;
}

typedef OxLocalToolOutput = ({
  String text,
  OxMemoryToolSources? memorySources,
  OxToolImage? image,
});
