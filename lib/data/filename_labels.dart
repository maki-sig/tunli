String cleanFilenameLabels(String basename) => basename
    .replaceFirst(RegExp(r'^\d{1,3}[ ._-]+'), '')
    .replaceAll('_', ' ')
    .trim();

({String left, String right})? splitFilenameLabels(String cleaned) {
  final separator = cleaned.indexOf(' - ');
  if (separator < 0) return null;
  final left = cleaned.substring(0, separator).trim();
  final right = cleaned.substring(separator + 3).trim();
  if (left.isEmpty || right.isEmpty) return null;
  return (left: left, right: right);
}
