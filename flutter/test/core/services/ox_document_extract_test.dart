import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_document_extract.dart';

const _schema = 'http://schemas.openxmlformats.org';
const _rel = '$_schema/officeDocument/2006/relationships';
const _word = '$_schema/wordprocessingml/2006/main';
const _presentation = '$_schema/presentationml/2006/main';
const _draw = '$_schema/drawingml/2006/main';
const _sheet = '$_schema/spreadsheetml/2006/main';
const _odf = 'urn:oasis:names:tc:opendocument:xmlns';

String _relations(List<String> items) =>
    '<Relationships xmlns="$_schema/package/2006/relationships">'
    '${items.join()}</Relationships>';

String _relation(
  String id,
  String type,
  String target, {
  bool external = false,
}) =>
    '<Relationship Id="$id" Type="$_rel/$type" Target="$target"'
    '${external ? ' TargetMode="External"' : ''}/>';

Archive _archive(Map<String, Object> files) {
  final archive = Archive();
  for (final file in files.entries) {
    archive.add(
      file.value is String
          ? ArchiveFile.string(file.key, file.value as String)
          : ArchiveFile.bytes(file.key, file.value as List<int>),
    );
  }
  return archive;
}

Uint8List _zip(Map<String, Object> files) =>
    ZipEncoder().encodeBytes(_archive(files));

String _wordBody(String body) =>
    '<w:document xmlns:w="$_word"><w:body>$body</w:body></w:document>';

String _paragraph(String body) => '<w:p><w:r><w:t>$body</w:t></w:r></w:p>';

Uint8List _docx(String body) => _zip({
  '_rels/.rels': _relations([
    _relation('main', 'officeDocument', '/book/main%20text.xml'),
  ]),
  'book/main text.xml': _wordBody(body),
});

String _slide(String body, {String tag = 'sld'}) =>
    '<p:$tag xmlns:p="$_presentation" xmlns:a="$_draw">'
    '<p:cSld><p:spTree>$body</p:spTree></p:cSld></p:$tag>';

String _shape(String text, {String? placeholder}) =>
    '<p:sp><p:nvSpPr><p:nvPr>'
    '${placeholder == null ? '' : '<p:ph type="$placeholder"/>'}'
    '</p:nvPr></p:nvSpPr><p:txBody><a:p><a:r><a:t>$text</a:t></a:r></a:p>'
    '</p:txBody></p:sp>';

String _worksheet(String rows) =>
    '<worksheet xmlns="$_sheet"><sheetData>$rows</sheetData></worksheet>';

Uint8List _openDocument(
  String type,
  String content, {
  bool manifest = false,
}) => _zip({
  if (!manifest) 'mimetype': 'application/vnd.oasis.opendocument.$type',
  if (manifest)
    'META-INF/manifest.xml':
        '<m:manifest xmlns:m="$_odf:manifest:1.0"><m:file-entry '
        'm:full-path="/" m:media-type="application/vnd.oasis.opendocument.$type"/>'
        '</m:manifest>',
  'content.xml':
      '<o:document-content xmlns:o="$_odf:office:1.0" '
      'xmlns:x="$_odf:text:1.0" xmlns:d="$_odf:drawing:1.0" '
      'xmlns:p="$_odf:presentation:1.0" xmlns:t="$_odf:table:1.0">'
      '<o:body><o:$type>$content</o:$type></o:body></o:document-content>',
});

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('ox-document-'));
  tearDown(() => directory.deleteSync(recursive: true));

  File put(String name, List<int> bytes) =>
      File('${directory.path}/$name')..writeAsBytesSync(bytes);

  OxExtractedDocument read(String name, List<int> bytes) =>
      OxDocumentExtract.read(path: put(name, bytes).path, name: name);

  test('DOCX 依正文顺序读取段落与表格，核验同一批原件字节', () async {
    final bytes = _docx(
      '<w:p><w:r><w:t>Meeting</w:t><w:tab/><w:t>agenda</w:t><w:br/>'
      '<w:t xml:space="preserve"> update</w:t></w:r>'
      '<w:del><w:r><w:t>removed draft</w:t></w:r></w:del></w:p>'
      '<w:p/><w:tbl><w:tr><w:tc>${_paragraph('Table note &amp; owner')}'
      '</w:tc></w:tr></w:tbl>',
    );
    final path = put('handoff.bin', bytes).path;
    final digest = sha256.convert(bytes).toString();
    expect(OxDocumentExtract.supportsName('Notes.DOCX'), isTrue);
    expect(OxDocumentExtract.supportsName('Notes.doc'), isFalse);
    final result = await Isolate.run(
      () => OxDocumentExtract.read(
        path: path,
        name: 'Notes.DOCX',
        expectedBytes: bytes.length,
        expectedSha: digest,
      ),
    );
    expect(result.partial, isFalse);
    expect(result.sections.map((section) => section.location), [
      '第 1 段',
      '第 3 段',
    ]);
    expect(result.sections.map((section) => section.text), [
      'Meeting\tagenda\n update',
      'Table note & owner',
    ]);
    expect(
      result.sections.every((section) => section.memberPath == null),
      isTrue,
    );
    expect(
      () => OxDocumentExtract.read(
        path: path,
        name: 'Notes.docx',
        expectedSha: 'wrong',
      ),
      throwsFormatException,
    );
  });

  test('PPTX 依关系顺序定位幻灯片和备注，损坏页保留原序号', () {
    final deck = read(
      'Plan.pptx',
      _zip({
        '_rels/.rels': _relations([
          _relation('main', 'officeDocument', 'ppt/presentation.xml'),
        ]),
        'ppt/presentation.xml':
            '<p:presentation xmlns:p="$_presentation" xmlns:r="$_rel">'
            '<p:sldIdLst><p:sldId id="256" r:id="start"/><p:sldId id="257" r:id="lost"/>'
            '<p:sldId id="258" r:id="end"/></p:sldIdLst></p:presentation>',
        'ppt/_rels/presentation.xml.rels': _relations([
          _relation('end', 'slide', '/ppt/slides/slide2.xml'),
          _relation('lost', 'slide', 'slides/slide3.xml'),
          _relation('start', 'slide', 'slides/slide9.xml'),
        ]),
        'ppt/slides/slide2.xml': _slide(_shape('Next steps')),
        'ppt/slides/slide3.xml': '<broken',
        'ppt/slides/slide9.xml': _slide(_shape('Planning notes')),
        'ppt/slides/_rels/slide9.xml.rels': _relations([
          _relation('note', 'notesSlide', '../notesSlides/notesSlide31.xml'),
          _relation(
            'link',
            'hyperlink',
            'https://example.invalid/resource',
            external: true,
          ),
        ]),
        'ppt/notesSlides/notesSlide31.xml': _slide(
          _shape('Follow up with the owner', placeholder: 'body') +
              _shape('1', placeholder: 'sldNum'),
          tag: 'notes',
        ),
        'ppt/slides/_rels/slide2.xml.rels': _relations([
          _relation(
            'external',
            'notesSlide',
            '../notesSlides/notesSlide31.xml',
            external: true,
          ),
        ]),
      }),
    );
    expect(deck.partial, isTrue);
    expect(deck.sections.map((section) => section.page), [1, 1, 3]);
    expect(deck.sections.map((section) => section.text), [
      'Planning notes',
      'Follow up with the owner',
      'Next steps',
    ]);
    expect(deck.sections[1].location, '第 1 张幻灯片 · 备注');
  });

  test('XLSX 依活页簿关系取值，保留工作表名、行号和单元格地址', () {
    final result = read(
      'Metrics.xlsx',
      _zip({
        '_rels/.rels': _relations([
          _relation('main', 'officeDocument', 'xl/workbook.xml'),
        ]),
        'xl/workbook.xml':
            '<workbook xmlns="$_sheet" xmlns:r="$_rel"><sheets>'
            '<sheet name="Summary" sheetId="8" r:id="summary"/>'
            '<sheet name="Details" sheetId="1" r:id="details"/></sheets></workbook>',
        'xl/_rels/workbook.xml.rels': _relations([
          _relation('details', 'worksheet', 'worksheets/sheet1.xml'),
          _relation('summary', 'worksheet', 'worksheets/sheet8.xml'),
          _relation('strings', 'sharedStrings', '/xl/Value%20strings.xml'),
        ]),
        'xl/worksheets/sheet8.xml': _worksheet(
          '<row r="4"><c r="B4" t="s"><v>0</v></c><c t="inlineStr"><is>'
          '<r><t>Inline</t></r><r><t>_x000A_note</t></r></is></c>'
          '<c r="D4" t="b"><v>1</v></c><c r="E4"><f>2+3</f><v>5</v></c>'
          '<c r="F4"><f>E4*2</f></c></row>',
        ),
        'xl/worksheets/sheet1.xml': _worksheet(
          '<row r="19"><c r="A19" t="s"><v>18</v></c>'
          '<c r="E19" t="e"><v>#N/A</v></c></row>',
        ),
        'xl/Value strings.xml':
            '<sst xmlns="$_sheet"><si><r><t>Budget </t></r><r><t>review</t></r>'
            '<rPh sb="0" eb="1"><t>phonetic guide</t></rPh></si></sst>',
      }),
    );
    expect(result.partial, isTrue);
    expect(result.sections.map((section) => section.location), [
      '工作表 Summary · 第 4 行',
      '工作表 Details · 第 19 行',
    ]);
    expect(result.sections.map((section) => section.text), [
      'B4: Budget review\tC4: Inline\nnote\tD4: TRUE\tE4: 5\tF4: =E4*2',
      'E19: #N/A',
    ]);
  });

  test('ZIP 保留安全成员路径，校验正文 CRC，限定嵌套 Office 提取', () {
    final archive = _archive({
      'docs/review.docx': _docx(_paragraph('Nested review')),
      'docs/README': 'Folder contents',
      'docs/recheck.zip': _zip({'outside.txt': 'Deeper content'}),
      'docs/illustration.png': [0x89, 0x50, 0x4e, 0x47],
      '../outside.txt': 'Outside the archive root',
    });
    final old = utf8.encode('Verified content');
    archive.add(ArchiveFile.noCompress('damaged.txt', old.length, old));
    final bytes = ZipEncoder().encodeBytes(archive);
    final offset = latin1.decode(bytes).indexOf(latin1.decode(old));
    expect(offset, greaterThanOrEqualTo(0));
    bytes[offset] = 0x58;
    final result = read('Project.zip', bytes);
    expect(result.partial, isTrue);
    final members = {
      for (final entry in result.sections) entry.memberPath: entry.text,
    };
    expect(members, {
      'docs/review.docx': 'Nested review',
      'docs/README': 'Folder contents',
      'docs/recheck.zip': '',
      'docs/illustration.png': '',
      'damaged.txt': '',
    });
  });

  test('TAR 与 gzip 压缩的 TAR 保留成员路径和链接名称', () {
    final archive = _archive({
      './reports/README': 'Index report',
      './reports/utf16.txt': [0xff, 0xfe, 0x2a, 0x79, 0x3d, 0xd8, 0x00, 0xde],
      './reports/table.docx': _docx(_paragraph('Archived document')),
    });
    archive.add(ArchiveFile.symlink('./reference.txt', 'reports/README'));
    final tar = TarEncoder().encodeBytes(archive);
    for (final fixture in {
      'records.tar': tar,
      'records.tar.gz': gzip.encode(tar),
      'records.tgz': gzip.encode(tar),
    }.entries) {
      final result = read(fixture.key, fixture.value);
      expect(result.partial, isFalse);
      expect(
        {
          for (final section in result.sections)
            section.memberPath: section.text,
        },
        {
          'reports/README': 'Index report',
          'reports/utf16.txt': '礪😀',
          'reports/table.docx': 'Archived document',
          'reference.txt': '',
        },
      );
    }
  });

  test('ODF 识别命名空间、段落与备注，按重复记录定位工作表范围', () {
    final text = read(
      'Report.odt',
      _openDocument(
        'text',
        '<x:h>Summary</x:h><x:p>A<x:s x:c="3"/>plan<x:tab/>ready'
            '<o:annotation><x:p>Reviewer comment</x:p></o:annotation></x:p>',
      ),
    );
    expect(text.partial, isFalse);
    expect(text.sections.map((row) => row.text), [
      'Summary',
      'A   plan\tready',
    ]);

    final deck = read(
      'Report.odp',
      _openDocument(
        'presentation',
        '<d:page d:name="Agenda"><d:frame><d:text-box><x:p>Review outline</x:p>'
            '</d:text-box></d:frame><p:notes><d:frame><d:text-box><x:p>Read aloud</x:p>'
            '</d:text-box></d:frame><d:frame p:class="page-number"><d:text-box>'
            '<x:p>Placeholder number</x:p></d:text-box></d:frame></p:notes>'
            '</d:page><d:page d:name="End"/>',
      ),
    );
    expect(deck.partial, isFalse);
    expect(deck.sections.map((row) => row.page), [1, 1, 2]);
    expect(deck.sections.map((row) => row.text), [
      'Review outline',
      'Read aloud',
      '',
    ]);
    expect(deck.sections[1].location, '第 1 张幻灯片 · 备注');

    final grid = read(
      'Report.ods',
      _openDocument(
        'spreadsheet',
        '<t:table t:name="Quarter 1"><t:table-row t:number-rows-repeated="4">'
            '<t:table-cell t:number-columns-repeated="3"/></t:table-row>'
            '<t:table-row-group><t:table-row t:number-rows-repeated="2">'
            '<t:covered-table-cell/><t:table-cell t:number-columns-repeated="3">'
            '<x:p>Forecast</x:p></t:table-cell><t:table-cell o:value-type="date" '
            'o:date-value="2026-02-02"/></t:table-row></t:table-row-group></t:table>',
        manifest: true,
      ),
    );
    expect(grid.partial, isFalse);
    expect(grid.sections.single.location, '工作表 Quarter 1 · 第 5–6 行');
    expect(grid.sections.single.text, 'B5:D6: Forecast\tE5:E6: 2026-02-02');
    expect(
      () => read('Wrong.odt', _openDocument('presentation', '<d:page/>')),
      throwsFormatException,
    );
  });

  test('忽略重名成员和超限文本，拒绝外部正文和文档类型声明', () {
    final good = _zip({
      'aaa.txt': 'Ambiguous first',
      'bbb.txt': 'Ambiguous second',
      'large.txt': Uint8List(2 * 1024 * 1024 + 1),
      'valid.txt': 'Independent item',
    });
    final bytes = Uint8List.fromList(
      latin1.encode(latin1.decode(good).replaceAll('bbb.txt', 'aaa.txt')),
    );
    final embedded = read('archive.zip', bytes);
    expect(embedded.partial, isTrue);
    expect(
      {for (final item in embedded.sections) item.memberPath: item.text},
      {'large.txt': '', 'valid.txt': 'Independent item'},
    );
    expect(
      () => read(
        'document.docx',
        _zip({
          '_rels/.rels': _relations([
            _relation(
              'main',
              'officeDocument',
              'word/document.xml',
              external: true,
            ),
          ]),
          'word/document.xml': _wordBody(_paragraph('Unrelated local part')),
        }),
      ),
      throwsFormatException,
    );
    expect(
      () => read(
        'document.docx',
        _zip({
          '_rels/.rels': _relations([
            _relation('main', 'officeDocument', 'word/document.xml'),
          ]),
          'word/document.xml':
              '<!DOCTYPE w:document SYSTEM "external.dtd">'
              '${_wordBody(_paragraph('External declaration'))}',
        }),
      ),
      throwsFormatException,
    );
    expect(
      () => read('random.zip', utf8.encode('Plain content')),
      throwsFormatException,
    );
  });
}
