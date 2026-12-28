import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/category_blocks.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/data/database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

BlockedTemplate _t(
  String key, {
  String content = 'msg',
  int created = 100,
  String sender = 'BANK',
}) => BlockedTemplate(
  key: key,
  sender: sender,
  content: content,
  messageDate: DateTime.fromMillisecondsSinceEpoch(50),
  createdAt: DateTime.fromMillisecondsSinceEpoch(created),
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late CategoryBlocks blocks;
  late CategoryRules rules;
  late List<int> ids;

  setUp(() async {
    db = await openTestDb();
    blocks = CategoryBlocks(db);
    rules = CategoryRules(db);
    ids = await categoryIds(db);
  });

  tearDown(() => db.close());

  test('add stores the message and list returns it', () async {
    await blocks.add(_t('k', content: 'hello', sender: 'SHOP'));
    expect(await blocks.isBlocked('k'), isTrue);
    expect(await blocks.isBlocked('x'), isFalse);
    final got = (await blocks.list()).single;
    expect(got.key, 'k');
    expect(got.sender, 'SHOP');
    expect(got.content, 'hello');
    expect(got.messageDate, DateTime.fromMillisecondsSinceEpoch(50));
    expect(got.createdAt, DateTime.fromMillisecondsSinceEpoch(100));
  });

  test("add deletes the key's rule", () async {
    await rules.upsert('k', ids[1], nowMs: 1);
    await rules.upsert('other', ids[1], nowMs: 1);
    await blocks.add(_t('k'));
    expect(await db.query(AppDatabase.categoryRulesTable), hasLength(1));
    expect(await rules.lookup('other'), ids[1]);
  });

  test('add on an already-blocked key keeps the first message', () async {
    await blocks.add(_t('k', content: 'first', created: 1));
    await blocks.add(_t('k', content: 'second', created: 2));
    final all = await blocks.list();
    expect(all, hasLength(1));
    expect(all.single.content, 'first');
  });

  test('list is newest block first', () async {
    await blocks.add(_t('a', created: 1));
    await blocks.add(_t('c', created: 3));
    await blocks.add(_t('b', created: 2));
    expect((await blocks.list()).map((t) => t.key), ['c', 'b', 'a']);
  });

  test('remove deletes only that key', () async {
    await blocks.add(_t('a'));
    await blocks.add(_t('b'));
    await blocks.remove('a');
    expect((await blocks.list()).map((t) => t.key), ['b']);
  });

  test('the stored message survives deleting its transaction', () async {
    final sms = await insertSms(db, sender: 'BANK', content: 'body', ts: 5);
    final tx = await insertTx(
      db,
      messageId: sms,
      amount: '10',
      type: 'debit',
      date: DateTime.fromMillisecondsSinceEpoch(5),
    );
    await blocks.add(_t('k', content: 'body'));
    await db.delete(
      AppDatabase.transactionsTable,
      where: 'id = ?',
      whereArgs: [tx],
    );
    expect((await blocks.list()).single.content, 'body');
  });

  test('undo after unblock removes a rule taught in between', () async {
    await blocks.add(_t('k'));
    await blocks.remove('k');
    await rules.upsert('k', ids[1], nowMs: 1);
    await blocks.add(_t('k'));
    expect(
      await db.query(
        AppDatabase.categoryRulesTable,
        where: 'key = ?',
        whereArgs: ['k'],
      ),
      isEmpty,
    );
  });

  test('rekey recomputes keys and drops null keys', () async {
    await blocks.add(_t('old1', content: 'alpha 1'));
    await blocks.add(_t('old2', content: '123'));
    await rules.upsert('alpha', ids[1], nowMs: 1);
    await blocks.rekey((c) => c == '123' ? null : c.split(' ').first);
    final all = await blocks.list();
    expect(all.map((t) => t.key), ['alpha']);
    expect(all.single.content, 'alpha 1');
    expect(await db.query(AppDatabase.categoryRulesTable), isEmpty);
  });

  test('rekey keeps the newest on a collision', () async {
    await blocks.add(_t('a', content: 'same x', created: 1));
    await blocks.add(_t('b', content: 'same y', created: 2));
    await blocks.rekey((c) => 'same');
    final all = await blocks.list();
    expect(all, hasLength(1));
    expect(all.single.key, 'same');
    expect(all.single.content, 'same y');
  });

  test('deleteBlocked removes rules for blocked keys only', () async {
    await rules.upsert('blocked', ids[1], nowMs: 1);
    await rules.upsert('free', ids[1], nowMs: 1);
    await db.insert(AppDatabase.categoryBlocksTable, {
      'key': 'blocked',
      'sender': 's',
      'content': 'c',
      'message_date': 1,
      'created_at': 1,
    });
    await rules.deleteBlocked();
    final left = await db.query(AppDatabase.categoryRulesTable);
    expect(left.map((r) => r['key']), ['free']);
  });
}
