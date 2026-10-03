import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/utils/message_text_envelope.dart';

void main() {
  test('returns only the body of a normal reply', () {
    const value = 'Reply to John: original [[reply:4517:1788122094641]]\nanswer';

    final reply = parseReplyMessageEnvelope(value);

    expect(reply?.name, 'John');
    expect(reply?.preview, 'original');
    expect(reply?.body, 'answer');
    expect(visibleMessageBody(value), 'answer');
  });

  test('repairs a reply created from another raw reply envelope', () {
    const value =
        'Reply to Alex Ro: Reply to John: original '
        '[[reply:4517:1788122094641]]\n'
        'first answer [[rep [[reply:4518:1788122112068]]\n'
        'second answer';

    final reply = parseReplyMessageEnvelope(value);

    expect(reply?.name, 'Alex Ro');
    expect(reply?.messageId, '4518');
    expect(reply?.body, 'second answer');
    expect(visibleReplyPreview(reply!.preview), 'first answer');
    expect(visibleMessageBody(value), 'second answer');
  });

  test('unwraps forwarded text for conversation previews', () {
    expect(visibleMessageBody('FORWARDED|John|visible text'), 'visible text');
  });
}
