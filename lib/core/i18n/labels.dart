/// Russian display labels for backend status/enum strings - mirrors
/// app/frontend/src/utils/orderStatus.js so the same raw value reads the
/// same way on the site and in the other apps.
const orderStatusLabels = {
  'pending': 'В ожидании',
  'confirmed': 'Подтверждён',
  'processing': 'В обработке',
  'out_for_delivery': 'В доставке',
  'delivered': 'Доставлен',
  'canceled': 'Отменён',
  'returned': 'Возвращён',
  'failed': 'Не удался',
};

String orderStatusLabel(String? status) => orderStatusLabels[status] ?? status ?? '';
