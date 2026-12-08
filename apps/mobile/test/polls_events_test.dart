import 'package:flutter_test/flutter_test.dart';
import 'package:pingo/core/models.dart';

void main() {
  test('polls, votes, events and RSVPs survive encode/decode and votes are bookkeeping', () {
    final poll = MessageContent.decode(const MessageContent.structured('poll', {'q': 'Pizza?', 'options': ['Yes', 'No'], 'multi': false}).encode());
    expect(poll.type, 'poll');
    expect(poll.meta?['q'], 'Pizza?');
    expect(poll.meta?['options'], ['Yes', 'No']);
    expect(poll.preview, contains('Pizza?'));
    expect(poll.isBookkeeping, isFalse);

    final vote = MessageContent.decode(const MessageContent.structured('poll_vote', {'poll': 7, 'c': [1]}).encode());
    expect(vote.type, 'poll_vote');
    expect(vote.meta?['poll'], 7);
    expect(vote.isBookkeeping, isTrue);

    final ev = MessageContent.decode(const MessageContent.structured('event', {'title': 'Braai', 'at': '2026-12-20T16:00:00Z'}).encode());
    expect(ev.type, 'event');
    expect(ev.meta?['title'], 'Braai');
    final rsvp = MessageContent.decode(const MessageContent.structured('event_rsvp', {'event': 9, 'a': 'going'}).encode());
    expect(rsvp.isBookkeeping, isTrue);
  });
}
