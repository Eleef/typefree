import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/speech_input/transcript_composer.dart';

void main() {
  test('keeps partial preview separate from final transcript', () {
    final composer = TranscriptComposer();

    composer.applyPartial('hello   world');

    expect(composer.snapshot.partialTranscript, 'hello world');
    expect(composer.snapshot.finalTranscript, isEmpty);

    composer.applyFinal('hello world');

    expect(composer.snapshot.partialTranscript, isEmpty);
    expect(composer.snapshot.finalTranscript, 'hello world');
  });

  test('reset clears the full draft', () {
    final composer = TranscriptComposer();

    composer.applyPartial('draft');
    composer.applyFinal('final');
    composer.reset();

    expect(composer.snapshot.hasDraft, isFalse);
    expect(composer.snapshot.partialTranscript, isEmpty);
    expect(composer.snapshot.finalTranscript, isEmpty);
  });
}
