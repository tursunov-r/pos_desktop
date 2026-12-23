import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import 'return_receipt.dart';

String moneyOrDash(double? v) => v == null ? 'цена неизвестна' : formatMoney(v);

/// One receipt line: name, barcode, «цена × кол-во = сумма» and how much of
/// it has already been returned. [leading]/[trailing] hold the return
/// checkbox and quantity field.
class ReceiptLineView extends StatelessWidget {
  const ReceiptLineView({super.key, required this.line, this.leading, this.trailing, this.showReturned = true});

  final ReceiptLine line;
  final Widget? leading;
  final Widget? trailing;
  final bool showReturned;

  @override
  Widget build(BuildContext context) {
    final grey = TextStyle(color: Colors.grey.shade700, fontSize: 13);
    final returned = line.returnedQty;
    final fullyReturned = showReturned && line.remainingQty <= 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ?leading,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: fullyReturned ? Colors.grey : null,
                    decoration: fullyReturned ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text('Штрихкод: ${line.barcode ?? '—'}', style: grey),
                Text(
                  '${moneyOrDash(line.price)} × ${line.quantity} шт.'
                  '${line.discount > 0 ? ' − скидка ${formatMoney(line.discount)}' : ''}',
                  style: grey,
                ),
                if (showReturned && returned > 0)
                  Text(
                    fullyReturned
                        ? 'Возвращено полностью (${moneyOrDash(line.refundFor(returned))})'
                        : 'Возвращено $returned шт. (${moneyOrDash(line.refundFor(returned))}), '
                            'можно вернуть ещё ${line.remainingQty}',
                    style: const TextStyle(color: Colors.deepOrange, fontSize: 13),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(moneyOrDash(line.lineTotal), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}
