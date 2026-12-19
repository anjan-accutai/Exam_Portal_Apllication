import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'file_saver_io.dart' if (dart.library.js_interop) 'file_saver_web.dart';

class FileSaver {
  static Future<String?> saveAndOpen(
    Uint8List bytes,
    String fileName, {
    bool openAfterSave = true,
  }) {
    return saveAndOpenImpl(bytes, fileName, openAfterSave: openAfterSave);
  }

  static Future<Uint8List?> readPickedBytes(PlatformFile file) {
    return readPickedBytesImpl(file);
  }
}
