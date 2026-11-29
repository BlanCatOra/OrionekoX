part of 'workspace_page.dart';

typedef _CsvPreview = ({List<List<String>> rows, int width, bool partial});

final _csvField = RegExp(r'"(?:[^"]|"")*"|[^",\r\n]*');

_CsvPreview? _readCsvPreview(String text) {
  const rowLimit = 60;
  const columnLimit = 24;
  final rows = <List<String>>[];
  var row = <String>[];
  var offset = 0;
  var width = 0;
  var partial = false;
  while (rows.length < rowLimit) {
    final match = _csvField.matchAsPrefix(text, offset)!;
    final field = match[0]!;
    if (row.length < columnLimit) {
      row.add(
        field.startsWith('"')
            ? field.substring(1, field.length - 1).replaceAll('""', '"')
            : field,
      );
    } else {
      partial = true;
    }
    offset = match.end;
    if (offset < text.length && text[offset] == ',') {
      offset++;
      continue;
    }
    if (offset < text.length) {
      final newline = text[offset++];
      if (newline != '\n' && newline != '\r') return null;
      if (newline == '\r' && offset < text.length && text[offset] == '\n') {
        offset++;
      }
    }
    rows.add(row);
    if (row.length > width) width = row.length;
    if (offset == text.length) break;
    row = <String>[];
  }
  return (rows: rows, width: width, partial: partial || offset < text.length);
}

class _WorkspaceCsvTable extends StatelessWidget {
  const _WorkspaceCsvTable({required this.content});

  final String content;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final table = _readCsvPreview(content);
    if (table == null) {
      return Text('无法按表格预览。可切换到原文。', style: t.typography.bodyMuted);
    }
    final border = BorderSide(color: t.colors.borderSubtle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (table.partial) ...[
          Text('预览节选。切换原文可阅读全文。', style: t.typography.bodyMuted),
          SizedBox(height: t.spacing.sm),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (table.width * 144.0).clamp(
              constraints.maxWidth,
              double.infinity,
            );
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Table(
                  border: TableBorder(
                    top: border,
                    right: border,
                    bottom: border,
                    left: border,
                    horizontalInside: border,
                    verticalInside: border,
                  ),
                  children: [
                    for (final (index, row) in table.rows.indexed)
                      TableRow(
                        decoration: index.isOdd
                            ? BoxDecoration(color: t.colors.surfaceSubtle)
                            : null,
                        children: [
                          for (var column = 0; column < table.width; column++)
                            Padding(
                              padding: EdgeInsets.all(t.spacing.sm),
                              child: Text(
                                column < row.length ? row[column] : '',
                                style: t.typography.body,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
