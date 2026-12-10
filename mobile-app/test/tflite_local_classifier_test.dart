import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/services/classification/local_model.dart';
import 'package:pawlet/services/classification/tflite_local_classifier.dart';

/// Stands in for the native run: records how many inferences overlap.
class _ProbeClassifier extends TfliteLocalClassifier {
  int active = 0;
  int maxActive = 0;

  @override
  Future<LocalPrediction?> runInference(String content) async {
    active++;
    if (active > maxActive) maxActive = active;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    active--;
    return LocalPrediction(classLabel: content, classConfidence: 1, spans: []);
  }
}

void main() {
  test('overlapping infer calls run one at a time, in call order', () async {
    final classifier = _ProbeClassifier();

    final results = await Future.wait([
      classifier.infer('first'),
      classifier.infer('second'),
      classifier.infer('third'),
    ]);

    expect(classifier.maxActive, 1);
    expect(results.map((p) => p!.classLabel), ['first', 'second', 'third']);
  });
}
