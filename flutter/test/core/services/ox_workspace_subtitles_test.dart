import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_subtitles.dart';

void main() {
  test('SubRip 保留多行、重复标识与重叠时间，处理 BOM 和有限排版', () {
    const input =
        '\ufeff7\r\n'
        '00:00:01,125 --> 00:00:02,950 X1:20 X2:30\r\n'
        '<i>海港 &amp; 书页</i>\r\n第二行<br/>第三行\r\n\r\n'
        '7\r\n00:00:02.500 --> 00:00:03.600\r\n'
        '{\\an8}<font color="#fff">重叠</font> &lt;b&gt;\r\n\r\n'
        '8\r\n00:00:03,700 --> 00:00:03,600\r\n无效区间';
    expect(OxWorkspaceSubtitles.parse(input), [
      (startMs: 1125, endMs: 2950, text: '海港 & 书页\n第二行\n第三行'),
      (startMs: 2500, endMs: 3600, text: '重叠 <b>'),
    ]);
  });

  test('WebVTT 支持标题、注记、位置设置与 cue 内时间标记', () {
    const input = '''\ufeffWEBVTT - chart captions
Kind: captions

NOTE original metadata
00:00.000 --> 00:12.500
此块不进入正文

STYLE
::cue { color: red }

REGION
id:shore

pier
00:00.250 --> 00:03.090 line:90% region:shore
<v Crew><c.blue>Look</c> <00:01.000> &#x6e2f;口</v>

pier
00:00:02.001 --> 00:04.500 align:start
<lang zh>后半句</lang>
''';
    expect(OxWorkspaceSubtitles.parse(input), [
      (startMs: 250, endMs: 3090, text: 'Look  港口'),
      (startMs: 2001, endMs: 4500, text: '后半句'),
    ]);
    expect(OxWorkspaceSubtitles.parse('WEBVTT'), isEmpty);
    expect(
      OxWorkspaceSubtitles.parse('00:60:00,000 --> 00:61:00,000\n无效'),
      isEmpty,
    );
  });

  test('拒绝超出总长度、单段长度和字幕条数的输入', () {
    expect(
      () =>
          OxWorkspaceSubtitles.parse('x' * (OxWorkspaceSubtitles.maxBytes + 1)),
      throwsFormatException,
    );
    expect(
      () =>
          OxWorkspaceSubtitles.parse('00:01.000 --> 00:02.000\n${'a' * 8193}'),
      throwsFormatException,
    );
    expect(
      () => OxWorkspaceSubtitles.parse('00:01.000 --> 00:02.000\nx\n\n' * 8193),
      throwsFormatException,
    );
  });
}
