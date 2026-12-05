import 'dart:convert';
import 'dart:io';

Future<void> writeJsonAtomically(File file, Map<String, Object?> json) async {
  await file.parent.create(recursive: true);
  final temp = File('${file.path}.tmp');
  final backup = File('${file.path}.bak');
  await temp.writeAsString(jsonEncode(json), flush: true);
  try {
    await temp.rename(file.path);
  } on FileSystemException {
    if (!await file.exists()) rethrow;
    if (await backup.exists()) await backup.delete();
    await file.rename(backup.path);
    try {
      await temp.rename(file.path);
    } on FileSystemException {
      await backup.rename(file.path);
      rethrow;
    }
  }
  try {
    if (await backup.exists()) await backup.delete();
  } on FileSystemException {
    // The new file is already committed.
  }
}
