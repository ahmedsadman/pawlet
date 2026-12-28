import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/services/categorization/category_key.dart';

void main() {
  const mtb =
      'successful purchase transaction of bdt from agora japan garden by mtb card on at current balance bdt helpline';

  final cases = <String, (String, String?)>{
    'MTB purchase': (
      'Successful purchase transaction of BDT 1,826.07 from  AGORA - JAPAN GARDEN by MTB card- 7032***9409 on 29-Aug-26 at 06:30 pm. Current balance BDT 397,584.49. Helpline 16219',
      mtb,
    ),
    'formatting noise matches': (
      'Successful purchase transaction of BDT 2,154.35 from AGORA-JAPAN GARDEN\nby MTB card 7032***9409 on 05-Sep-26 at 08:15 am Current balance BDT 162,329.99 Helpline 16219',
      mtb,
    ),
    'UCB digits in shop': (
      'UCB Card# 1967(ID#4136430) charged at KACHABAZAR-MIRPUR-10 for BDT 371.50 on 16:01 25.01.26. Avl limit BDT 209214.6',
      'ucb card id charged at kachabazar mirpur for bdt on avl limit bdt',
    ),
    'BRAC time + tz': (
      'BDT 11,320 transacted at CHAYA HOME DECOR on 13/10/26 [04:03:21 PM BST] using Card#***6881. Available balance: BDT 488,680. Helpline 16221.',
      'bdt transacted at chaya home decor on using card available balance bdt helpline',
    ),
    'City Bank URL': (
      '11-Aug-2026 E-COMM/POS TXN Tk. 1,385 Purchased Tk. 3,82,136 Balance A/C: 3243***5208 Please rate us: https://s.cbl.fyi/s/nIGbQ8V',
      'e comm pos txn tk purchased tk balance a c please rate us',
    ),
    'DBBL glued amount + short link': (
      'Dear Sir, your A/C ***8053 debited (ATM Cash Withdrawal) by Tk500.00 on 19-02-2026 09:05:13 AM C/B Tk3,276.85. NexusPay https://bit.ly/nexuspay',
      'dear sir your a c debited atm cash withdrawal by tk on c b tk nexuspay',
    ),
    'EBL phone in shop': (
      'EBL CARDS: Purchase txn BDT 898 from Foodpanda Limi+8801681523. Card 821713**2376 on 03-Jul-26 08:28:16 PM BST. Balance: BDT 510060.61. EBL Helpline 16230',
      'ebl cards purchase txn bdt from foodpanda limi card on balance bdt ebl helpline',
    ),
    'month glued to year': (
      'Monthly bill 4238****3241 JUL2026; Total Due: BDT 8020.00',
      'monthly bill total due bdt',
    ),
    'month name outside a date survives': (
      'Purchase at MAY FLOWER on 05-May-26',
      'purchase at may flower on',
    ),
    'Bengali words stay whole': (
      'আপনার একাউন্ট থেকে ৬০০ টাকা কেটে নেওয়া হয়েছে',
      'আপনার একাউন্ট থেকে টাকা কেটে নেওয়া হয়েছে',
    ),
    'nothing left -> null': ('1,250.00 12/12/26 10:00', null),
  };

  for (final e in cases.entries) {
    test(e.key, () => expect(categoryKey(e.value.$1), e.value.$2));
  }
}
