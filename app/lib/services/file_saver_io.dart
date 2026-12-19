import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

Future<String?> saveAndOpenImpl(
  Uint8List bytes,
  String fileName, {
  bool openAfterSave = true,
}) async {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    final outputPath = await FilePicker.platform.saveFile(
      dialogTitle: 'Save $fileName',
      fileName: fileName,
    );
    if (outputPath == null || outputPath.isEmpty) return null;
    final file = File(outputPath);
    await file.writeAsBytes(bytes, flush: true);
    if (openAfterSave) {
      await OpenFilex.open(outputPath);
    }
    return outputPath;
  }

  // Android / iOS:
  if (!openAfterSave) {
    final savedPath = await FilePicker.platform.saveFile(
      dialogTitle: 'Save $fileName',
      fileName: fileName,
      bytes: bytes,
    );
    return savedPath;
  }

  final dir = await getTemporaryDirectory();
  final path = '${dir.path}/$fileName';
  final file = File(path);
  await file.writeAsBytes(bytes, flush: true);
  final openResult = await OpenFilex.open(path);
  if (openResult.type == ResultType.done) {
    return path;
  }

  // Fallback to Android system "Save" dialog if no viewer app handled the file intent.
  final savedPath = await FilePicker.platform.saveFile(
    dialogTitle: 'Save $fileName',
    fileName: fileName,
    bytes: bytes,
  );
  if (savedPath != null && savedPath.isNotEmpty) {
    return savedPath;
  }
  throw Exception(
    'Saved temporary file but could not open $fileName (${openResult.message}).',
  );
}

Future<Uint8List?> readPickedBytesImpl(PlatformFile file) async {
  if (file.bytes != null) return file.bytes;
  if (file.path != null) {
    return File(file.path!).readAsBytes();
  }
  return null;
}
