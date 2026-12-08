/// RFC 4180 quoting과 텍스트 셀 수식 실행 방지. BOM은 공유 계층에서 추가한다.
String exportCsv(List<String> header, Iterable<List<Object?>> rows) {
  String cell(Object? value) {
    var text = value?.toString() ?? '';
    if (value is! num &&
        RegExp(r'^[ \t\r\n]*[=+\-@]|^[\t\r\n]').hasMatch(text)) {
      text = "'$text";
    }
    if (text.contains(',') ||
        text.contains('"') ||
        text.contains('\r') ||
        text.contains('\n')) {
      text = '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }

  final lines = [
    header.map(cell).join(','),
    ...rows.map((row) => row.map(cell).join(','))
  ];
  return '${lines.join('\r\n')}\r\n';
}
