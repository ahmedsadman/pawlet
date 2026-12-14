import 'package:pawlet/services/xiaomi_setup.dart';

/// A scriptable [XiaomiSetup]: set [xiaomi] and [current], read [opened].
class FakeXiaomiSetup implements XiaomiSetup {
  FakeXiaomiSetup({this.xiaomi = true, XiaomiChecks? checks})
    : current = checks ?? XiaomiChecks.unknown;

  bool xiaomi;
  XiaomiChecks current;
  final List<XiaomiRow> opened = [];

  @override
  Future<bool> isXiaomi() async => xiaomi;

  @override
  Future<XiaomiChecks> checks() async => current;

  @override
  Future<bool> open(XiaomiRow row) async {
    opened.add(row);
    return true;
  }
}
