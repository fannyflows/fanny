import 'package:fanny_mcp/fanny_mcp.dart';
import 'package:test/test.dart';

void main() {
  group('diffOutlines', () {
    test('marks added rows', () {
      final diff = diffOutlines(
        ['key=home type=Scaffold'],
        ['key=home type=Scaffold', 'key=save type=ElevatedButton text="Save"'],
      );
      expect(diff.added, 1);
      expect(diff.removed, 0);
      expect(diff.changed, 0);
      expect(diff.unchanged, 1);
      expect(diff.entries, hasLength(1));
      expect(diff.entries.single.mark, '+');
      expect(
        diff.entries.single.line,
        'type=ElevatedButton text="Save" key=save',
      );
    });

    test('marks removed rows', () {
      final diff = diffOutlines(
        ['key=home type=Scaffold', 'key=save type=ElevatedButton text="Save"'],
        ['key=home type=Scaffold'],
      );
      expect(diff.added, 0);
      expect(diff.removed, 1);
      expect(diff.changed, 0);
      expect(diff.unchanged, 1);
      expect(diff.entries.single.mark, '-');
      expect(
        diff.entries.single.line,
        'type=ElevatedButton text="Save" key=save',
      );
    });

    test('marks a changed row that keeps its key', () {
      final diff = diffOutlines(
        ['key=email type=TextField text="Ada"'],
        ['key=email type=TextField text="Grace"'],
      );
      expect(diff.added, 0);
      expect(diff.removed, 0);
      expect(diff.changed, 1);
      expect(diff.unchanged, 0);
      expect(diff.entries.single.mark, '~');
      expect(diff.entries.single.line, 'type=TextField text="Grace" key=email');
    });

    test('marks a changed row that keeps its identifier', () {
      final diff = diffOutlines(
        ['identifier="email" type=TextField text="Ada"'],
        ['identifier="email" type=TextField text="Grace"'],
      );
      expect(diff.changed, 1);
      expect(diff.entries.single.mark, '~');
      expect(diff.entries.single.line, contains('identifier="email"'));
      expect(diff.entries.single.line, contains('text="Grace"'));
    });

    test('omits unchanged rows and reports the count', () {
      const rows = [
        'key=home type=Scaffold',
        'key=save type=ElevatedButton text="Save"',
      ];
      final diff = diffOutlines(rows, rows);
      expect(diff.isEmpty, isTrue);
      expect(diff.unchanged, 2);
      expect(diff.added, 0);
      expect(diff.removed, 0);
      expect(diff.changed, 0);
      expect(
        diff.text(status: 'stable', count: 2, truncated: false),
        'fanny-outline-diff/1 status=stable count=2 truncated=false '
        'added=0 removed=0 changed=0 unchanged=2',
      );
    });

    test('treats a keyless text change as a removal and an addition', () {
      final diff = diffOutlines(
        ['type=Text text="Hello"'],
        ['type=Text text="Goodbye"'],
      );
      expect(diff.changed, 0);
      expect(diff.removed, 1);
      expect(diff.added, 1);
      expect(diff.entries.map((entry) => entry.mark), ['-', '+']);
    });

    test('compares rows after compacting field order', () {
      final diff = diffOutlines(
        ['key=home type=Scaffold'],
        ['type=Scaffold key=home'],
      );
      expect(diff.unchanged, 1);
      expect(diff.isEmpty, isTrue);
    });
  });
}
