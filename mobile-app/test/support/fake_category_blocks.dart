import 'package:pawlet/data/category_blocks.dart';

/// In-memory [CategoryBlocks] for widget tests (newest block first).
class FakeCategoryBlocks implements CategoryBlocks {
  FakeCategoryBlocks([Iterable<BlockedTemplate> rows = const []])
    : rows = List.of(rows);

  final List<BlockedTemplate> rows;

  @override
  Future<List<BlockedTemplate>> list() async => List.of(rows);

  @override
  Future<void> remove(String key) async =>
      rows.removeWhere((t) => t.key == key);

  @override
  Future<void> add(BlockedTemplate t) async {
    if (rows.every((r) => r.key != t.key)) rows.insert(0, t);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

BlockedTemplate blockedTemplate(
  String key, {
  String sender = 'BANK',
  String content = 'msg',
  DateTime? messageDate,
}) => BlockedTemplate(
  key: key,
  sender: sender,
  content: content,
  messageDate: messageDate ?? DateTime(2020, 9, 15),
  createdAt: DateTime(2020, 9, 16),
);
