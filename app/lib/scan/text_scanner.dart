import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Reads the text on a photo, on the phone itself: no picture leaves the
/// device and it works without a connection. Returns the lines it found,
/// top to bottom. To use another reading service later, replace this one
/// function; the parsers in `parsers.dart` stay the same.
Future<List<String>> readTextLines(String imagePath) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final result = await recognizer.processImage(InputImage.fromFilePath(imagePath));
    return [
      for (final block in result.blocks)
        for (final line in block.lines) line.text,
    ];
  } finally {
    await recognizer.close();
  }
}
