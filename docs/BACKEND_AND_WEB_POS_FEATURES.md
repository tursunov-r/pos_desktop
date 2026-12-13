# POS / смены / касса / финансы — как реализовано на бэке и в вебе

Справочник для pos_desktop: что уже есть на бэкенде (`app/backend`) и в веб-админке
(`app/frontend`). Фичи добавляются сюда по одной, по мере реализации. Цель — когда
дойдём до pos_desktop, портировать то же самое 1:1 (те же эндпоинты, те же поля,
та же логика), без угадывания.

Все суммы — float, округление `round(x, 2)` на бэке перед отдачей.

---

## 1. Склады и привязка финансов (`AdminScope`)

Любая финансовая операция (продажа, возврат, инкассация, зарплата) обязана быть
привязана к конкретному складу — чтобы не было денег "висящих в никуде".

`app/backend/app/services/admin_scope.py`:

```python
@dataclass
class AdminScope:
    admin_id: int
    is_master: bool          # назначенных складов нет -> доступ ко всем
    warehouse_ids: list[int] # назначенные склады (пусто, если is_master)
    active_warehouse_id: int # склад ТЕКУЩЕЙ смены — куда падают продажи/касса прямо сейчас
```

- Админ без назначенных складов = `is_master` = безграничный доступ.
- `active_warehouse_id` берётся из `AdminShift.warehouse_id` открытой смены. Если
  смены нет — `0` (легаси "нет склада", не настоящий склад, для POS не годится).
- `can_access(warehouse_id)` — `is_master or warehouse_id in warehouse_ids`.

### Старт смены требует склад

`AdminShiftService.start_shift(admin_id, warehouse_id=None)`
(`app/backend/app/services/admin_shift_service.py`):

- Админу назначен ровно 1 склад → `warehouse_id` клиента игнорируется, берётся
  единственный назначенный.
- Админу назначено 0 складов (безлимитный) → `warehouse_id` **обязателен**,
  иначе `ValidationError("Выберите склад, на котором проходит смена")`. Раньше
  тут был тихий фолбэк на `warehouse_id=0` — именно это и роняло деньги "в никуда".
- Назначено 2+ складов → `warehouse_id` обязателен и должен быть среди
  назначенных, иначе `ValidationError`.

---

## 2. Касса (`CashRegister` / `CashRegisterTransaction`)

Одна касса на `(owner_type, owner_id)` — `owner_type` = `"warehouse"` или
`"seller"`. `owner_id=0` для `"warehouse"` **запрещён** — не настоящий склад.

Модели — `app/backend/app/models/cash_register.py`:

```python
CashRegister: id, owner_type, owner_id, balance
CashRegisterTransaction:
    id, register_id, type,              # "sale"|"refund"|"recount"|"withdrawal"|"payout"
    payment_method,                      # "cash"|"card" - только "cash" двигает balance
    amount, balance_after, status,       # "pending"|"completed"|"approved"|"rejected"
    reason, reference_type, reference_id,
    created_by_admin_id, decided_by_admin_id, decided_at
```

`payment_method` есть у КАЖДОЙ транзакции (не только продаж) — у recount/
withdrawal/payout всегда `"cash"` (касса физически хранит только нал), у
продажи может быть `"card"` (см. `record_card_sale` ниже) — информационная
строка, не меняющая `balance`.

Сервис — `app/backend/app/services/cash_register_service.py`:

- `record_cash_sale(owner_type, owner_id, amount, order_id, created_by_admin_id=0)`
  — кредитует кассу при оплате наличными (в т.ч. mixed-частично-наличная). Вызывается:
  - из `pos_service.place_order` (обычный POS-чек),
  - из `pos_service.sync_offline_sales` (офлайн-синк),
  - из `order_service.update_status` при переходе неоплачен→доставлен для
    `cash_on_delivery` (веб/интернет-заказ, доставленный курьером за наличные).
- `record_refund(owner_type, owner_id, amount, order_id, created_by_admin_id=0)`
  — списывает кассу при возврате POS-чека; **может уйти в минус** (без floor-guard),
  это легитимно если возврат больше, чем физически в кассе.
- `recount(owner_type, owner_id, new_balance, admin_id, note)` — админ вручную
  пересчитал нал и указал реальный остаток; создаёт транзакцию `type="recount"`,
  возвращает `{previous_balance, new_balance, difference, is_shortage, shortage_amount}`.
- `request_withdrawal(owner_type, owner_id, amount, category, comment, admin_id)`
  — заявка на инкассацию, `category` ∈ `("инкассация", "другое")`; "другое" требует
  комментарий. Создаётся как `status="pending"`, фактически не списывает баланс
  до `decide_withdrawal`.
- `decide_withdrawal(transaction_id, approve, admin_id, note)` — супер-админ
  подтверждает/отклоняет заявку; подтверждение реально списывает баланс (row-lock,
  защита от двойного решения при гонке). Возвращает **словарь**, не ORM-объект
  (раньше была голая `CashRegisterTransaction`):
  ```python
  {**_transaction_dict(...), "previous_balance": float | None, "new_balance": float | None}
  ```
  `previous_balance`/`new_balance` — баланс кассы до/после именно ЭТОЙ инкассации
  (оба `None` при отклонении — баланс не двигался). То же самое "было/стало",
  что уже показывает `recount`, только для инкассации — чтобы было видно, сколько
  физически осталось в кассе сразу после выдачи наличных. Веб (`WithdrawalQueue.vue`)
  показывает `"Касса #X: было Y, стало Z"` после одобрения.
- **`record_payout(warehouse_id, amount, payout_id, admin_id)`** — заменил
  `confirm_payout`. Больше НЕТ отдельного подтверждения супер-админом: касса
  списывается на сумму ЗП+комиссии СРАЗУ в момент закрытия смены (вызывается
  из `admin_payout_service.finish_work`, см. раздел 3), как будто это
  обычная продажа/возврат наличными. Может уйти в минус (`min_balance=-inf`,
  как у `record_refund`) — закрытие смены не должно падать из-за нехватки
  денег в кассе.
- `record_card_sale(owner_type, owner_id, amount, order_id, created_by_admin_id)`
  — логирует картой оплаченную часть продажи В ТОЙ ЖЕ истории операций кассы,
  что и наличные продажи (`type="sale"`, `payment_method="card"`), но баланс
  НЕ трогает (`balance_after` = текущий баланс без изменений) — картой платят
  мимо физической кассы, это чисто для видимости ("этот заказ был оплачен
  картой/наличными") в истории операций.
- `list_all_warehouse_registers()` — список касс по всем складам (для супер-админа),
  создаёт кассу "на лету" если её ещё не было (нулевой баланс).
- `list_transactions` / `list_pending_withdrawals` / `list_recent_payouts` — у
  каждой транзакции/выплаты резолвится `created_by_admin_name`/`admin_name` (ФИО,
  а не "Админ #N").

### Роуты — `app/backend/app/routes/admin_cash_register.py`
(префикс `/api/v1/admin/cash-register`)

| Метод | Путь | Кто | Назначение |
|---|---|---|---|
| GET | `/mine` | любой админ | резолвит СВОЮ кассу (`{owner_type:"warehouse", owner_id}`); `owner_id: null` если нет активного склада |
| GET | `/warehouses` | супер-админ | баланс касс по всем складам |
| GET | `/withdrawals/pending` | супер-админ | заявки на инкассацию, ожидающие решения |
| POST | `/withdrawals/{id}/decide` | супер-админ | подтвердить/отклонить заявку |
| GET | `/{owner_type}/{owner_id}` | владелец/супер-админ | короткая выжимка: касса + первая страница транзакций |
| GET | `/{owner_type}/{owner_id}/transactions` | супер-админ | полный список транзакций, фильтр `type`, пагинация |
| POST | `/{owner_type}/{owner_id}/recount` | право `cash_register_recount` | пересчёт |
| POST | `/{owner_type}/{owner_id}/withdrawals` | владелец | заявка на инкассацию |

Доступ к чужому складу (не своему и не супер-админ) → `AuthorizationError` (403,
не 401 — иначе фронт по ошибке разлогинивает админа).

### Отчёт по финансам склада — `AdminDashboardService.get_warehouse_finance_report`
(`app/backend/app/services/admin_dashboard_service.py`)

```python
net_profit = round(pos_summary["revenue"] - cost_of_goods - wages_paid, 2)
```

Важно: **инкассация (`other_withdrawals`) НЕ вычитается из `net_profit`** —
изъятие наличных из кассы это не убыток, деньги физически переданы бизнесу
(в банк/владельцу), а не потеряны. `other_withdrawals` в ответе есть (это
сумма ОДОБРЕННЫХ `type="withdrawal"` транзакций за период, `pending`
заявки не считаются), просто это отдельная информационная строка, в
прибыль не входит. `wages_paid` (сумма `type="payout"` транзакций — реально
выданная ЗП) наоборот ВЫЧИТАЕТСЯ из прибыли — это настоящий расход.

`wages_paid` всегда актуален, потому что `type="payout"` транзакция теперь
создаётся СРАЗУ при закрытии смены (`finish_work` → `record_payout`, раздел 3),
а не когда-нибудь потом при подтверждении супер-админом — отчёт не нужно
"ждать", он уже видит выплату в тот же момент, когда кассир закрыл смену.

---

## 3. Смены и зарплата (`AdminShift` / `AdminPayout` / `AdminCommissionTier`)

### Режимы оплаты (`Admin.wage_mode`)

`app/backend/app/models/admin.py`: `hourly_wage` (float), `wage_mode` (`"hourly"`
по умолчанию | `"per_shift"`), `shift_wage` (float, фикс за смену).

При старте смены все три поля **снэпшотятся** в `AdminShift` —
`hourly_wage_snapshot` / `wage_mode_snapshot` / `shift_wage_snapshot` — так что
смена платит по ставке на момент клок-ина, а не по текущим (возможно уже
изменённым) настройкам админа.

### Начисление (`AdminShiftService._credit_shift`, `app/backend/app/services/admin_shift_service.py`)

- **`per_shift`**: ничего не начисляется пока смена открыта. В момент
  `end_shift` (финальный вызов, `is_final=True`) начисляется `shift_wage_snapshot`
  целиком, один раз (защита от повторного начисления — проверка `accrued_wage != 0`).
- **`hourly`**: фоновый тик каждые 5 минут (`credit_tick`, запускается как asyncio
  задача на весь жизненный цикл процесса — `run_shift_wage_loop`) начисляет только
  ЦЕЛЫЕ отработанные часы. При `end_shift` (`is_final=True`) довдобавок
  пропорционально начисляется "хвостовой" неполный час — иначе смена короче часа
  закрывалась с 0.00.

### Ставка — только за ПЕРВУЮ смену в календарный день

`AdminShiftService._is_first_shift_today(shift)` — перед начислением (и в тике,
и в финальном расчёте) проверяет: есть ли у этого админа другая смена,
открытая СЕГОДНЯ, с меньшим `id`. Если да — начисление ставки пропускается
целиком (функция сразу `return`, ничего не пишет в `accrued_wage`), для любого
режима (`per_shift`/`hourly`). Если продавец закрыл смену и в тот же день открыл
новую — вторая (третья и т.д.) смена того же дня начисляет **только проценты
с продаж, ставка = 0**, независимо от того, сколько реально отработано часов
или что `shift_wage`/`hourly_wage` ненулевые. Комиссия (`AdminCommissionService`)
этим правилом не затронута — она считается от продаж за день целиком, не
по сменам.

`project_wage(shift, now, wage_eligible)` получил третий параметр —
вызывающий код (`get_status`, `admin_payout_service._compute_due`) сам один раз
находит `min(id)` среди сегодняшних смен админа и передаёт `shift.id ==
min_id` для каждой смены, чтобы ПРЕДПРОСМОТР до закрытия тоже показывал 0 за
вторую смену, а не полную ставку (иначе превью обещало бы деньги, которых
`end_shift` потом не заплатит).

### Проекция зарплаты ДО закрытия смены — `AdminShiftService.project_wage(shift, now)`

Критично: пока смена открыта, сырое `accrued_wage` НЕ актуально (`per_shift`
всегда 0 до закрытия, `hourly` не включает текущий неполный час). Любой экран,
который показывает "сколько заработано" **до** нажатия "завершить смену" (статус
смены, предпросмотр выплаты), должен использовать `project_wage`, а не читать
`accrued_wage` напрямую — иначе ЗП показывает 0, а комиссия (считается живьём)
нет. Это чинится здесь:

```python
@staticmethod
def project_wage(shift, now: datetime) -> float:
    if shift.status != "open":
        return shift.accrued_wage
    if shift.wage_mode_snapshot == "per_shift":
        return shift.shift_wage_snapshot
    elapsed_seconds = (now - shift.last_credited_at).total_seconds()
    if elapsed_seconds <= 0:
        return shift.accrued_wage
    elapsed_hours = elapsed_seconds / 3600
    return round(shift.accrued_wage + elapsed_hours * shift.hourly_wage_snapshot, 2)
```

Используется в `get_status` (сумма по сменам сегодня) и в
`admin_payout_service._compute_due` (предпросмотр выплаты).

### Комиссия (`AdminCommissionService.get_today_commission`, `app/backend/app/services/admin_commission_service.py`)

Ступенчатая (не прогрессивная): берутся сегодняшние POS-продажи админа
(`order_repository.get_admin_pos_sales_total`), среди `AdminCommissionTier`
(отсортированных по `min_sales_amount` возрастанию) находится самый высокий порог,
который сегодняшние продажи превысили — его `percent` применяется **ко всей** сумме
продаж, не маржинально.

```python
{"today_sales": ..., "applicable_percent": ..., "commission_amount": round(sales * percent / 100, 2)}
```

### Выплата (`AdminPayoutService`, `app/backend/app/services/admin_payout_service.py`)

`_compute_due(admin_id)` — сколько причитается ПРЯМО СЕЙЧАС сверх уже выплаченного
сегодня: `(today_wage - уже_выплачено_зп) + (today_commission - уже_выплачено_комиссии)`,
каждое зажато в `max(0, ...)`.

- `preview(admin_id)` → `GET /payout-preview` — просто `_compute_due`, ничего не
  мутирует, можно звать сколько угодно раз.
- `finish_work(admin_id)` → `POST /finish-work` — закрывает открытую смену (если
  есть), считает `_compute_due`, создаёт `AdminPayout` строку с этим инкрементом
  (**не всей суммой за день** — именно разницей с последней выплаты, так что
  "Завершить работу" можно жать повторно за день без двойной оплаты).

`AdminPayout` создаётся сразу `is_paid=True` — **нет** отдельного шага
подтверждения супер-админом. Как только `total_amount > 0`, `finish_work` сам
же вызывает `cash_register_service.record_payout(warehouse_id, total_amount,
payout.id, admin_id)`, списывая кассу склада ИМЕННО ЗАКРЫВШЕЙСЯ смены (берёт
`warehouse_id` из только что закрытой смены, а не через `get_admin_scope` —
тот резолвит "активный склад" по ОТКРЫТОЙ смене, которой уже нет). Кассир
как бы сам забирает свою ЗП+комиссию из кассы в момент закрытия смены —
супер-админу остаётся только посмотреть историю (`GET /payouts/recent`),
нечего одобрять. Это и даёт "финансовый отчёт всегда актуален": `wages_paid`
в отчёте (раздел 2) правильный СРАЗУ после закрытия смены, не когда-нибудь
потом, когда супер-админ зайдёт и нажмёт подтвердить.

`record_payout` может увести кассу в минус (как `record_refund`) — закрытие
смены не должно падать из-за нехватки наличных в кассе.

### Роуты — `app/backend/app/routes/admin_shift.py` (`/api/v1/admin/shifts`)

| Метод | Путь | Кто | Возвращает |
|---|---|---|---|
| POST | `/start` | любой админ | `{id, warehouse_id, started_at, hourly_wage_snapshot, accrued_wage, status, ...}` |
| POST | `/end` | любой админ | то же + `ended_at`, финально начисленная `accrued_wage` |
| GET | `/status` | любой админ | `{open, shift, elapsed_seconds, today_wage}` + расплющенная комиссия (`today_sales`, `applicable_percent`, `commission_amount`) |
| GET | `/payout-preview` | любой админ | `{wage_amount, commission_amount, total_amount, today_sales, applicable_percent}` |
| POST | `/finish-work` | любой админ | то же, что preview, но реально закрывает смену, создаёт `AdminPayout` (`is_paid=True`) И сразу списывает кассу (`record_payout`) |
| GET | `/payouts/recent` | супер-админ | история ПОСЛЕДНИХ `AdminPayout` (до 200) с `admin_name` — только просмотр, нечего подтверждать |

### Веб UI

- `app/frontend/src/views/admin/shifts/MyShift.vue` — тонкий pass-through:
  рисует `today_wage` / `commission_amount` / `today_sales` / `applicable_percent`
  из `/status` и `/payout-preview` / `/finish-work`, без собственной математики.
- `app/frontend/src/views/admin/shifts/PayoutsQueue.vue` — **чисто информационная**
  история выплат для
  супер-админа — читает `GET /payouts/recent`, никаких кнопок/действий (кнопка
  "Выдал наличку" и вызов `confirm-payout` убраны вместе с самим эндпоинтом);
  колонка "Админ" показывает `payout.admin_name || "Админ #${id}"`.

---

## 4. POS-касса — корзина, чек, кассовые операции

Единая фабрика роутов `_make_router()` в `app/backend/app/routes/pos.py` генерирует
ИДЕНТИЧНЫЕ эндпоинты на `/api/v1/admin/pos/*` и `/api/v1/seller/pos/*` — любой новый
роут корзины добавляется один раз внутри фабрики и появляется на обоих.

### Модель корзины

`PosCartItem`: `id, product_id, price, discount, quantity, variant, variations,
tax, tax_model`. Все итоги считаются **только** из этих полей —
`_build_cart_dict()` в `pos_service.py`:

```
subtotal = Σ price*qty
tax      = Σ tax*qty
item_discount = Σ discount*qty
ext_discount  = cart.ext_discount (flat, зажат в subtotal) или % от subtotal
total = max(subtotal + tax - ext_discount - coupon_discount, 0)
```

Значит правка цены/количества одной позиции **не требует** правки итогов — они
выводятся заново на каждый `GET`/мутацию.

### Построчная цена/скидка — исходная цена + % (поверх `PUT /price-update`)

`PosCartItem.original_price` — цена, зафиксированная в момент добавления позиции
в корзину (уже с учётом скидки самого товара, до любой правки кассиром). Не
меняется, пока позиция лежит в корзине — это фиксированный знаменатель для
процента скидки.

`_build_cart_item_dict` отдаёт дополнительно:
- `original_price` — зафиксированная цена при добавлении;
- `discount_percent` = `round(max(0, (original_price - price) / original_price * 100), 2)`
  — вычисляется на лету из `original_price`/`price`, отдельно не хранится.

Два способа редактирования одной и той же скидки, оба пишут в `price`:
- `PUT /price-update/{item_id}` (уже было) — кассир вводит цену напрямую;
  `discount_percent` в ответе просто пересчитывается.
- **`PUT /discount-percent-update/{item_id}`** (новое) — кассир вводит %;
  `PosService.update_item_discount_percent(seller_id, item_id, percent, owner_type)`
  считает `new_price = round(original_price * (1 - percent/100), 2)` и пишет его
  в `price`. `percent` обязан быть `0..100`, иначе `ValidationError`.

Важно: процент всегда считается от `original_price`, а НЕ от текущего `price` —
иначе повторные правки накапливались бы (скидка 10%, потом ещё 10% дала бы не
19%, а неверные 20% от уже уменьшенной цены). Повторный ввод одного и того же %
или возврат к 0% всегда даёт тот же результат, независимо от истории правок.

Веб (`AdminPos.vue`) показывает: зачёркнутую `original_price` (только если она
больше текущей), редактируемое поле цены, редактируемое поле `%`, сумму строки.
`admin_mobile`/`pos_desktop` показывают то же через диалоги по тапу на цену/%.

### Эндпоинты корзины (всё из `_make_router`)

| Метод | Путь | Делает |
|---|---|---|
| GET | `/cart` | текущая корзина |
| PUT | `/change-customer` | привязать покупателя к текущей корзине |
| POST | `/customer/add` | создать покупателя (нужен продавцу — у него нет доступа к `/admin/customer/add`) |
| GET | `/search-product` | поиск товара (постранично) |
| GET/POST/DELETE | `/quick-products` | "быстрые" товары кассира |
| POST | `/add-to-cart` | добавить товар (проверка остатка варианта) |
| PUT | `/quantity-update/{item_id}` | изменить количество (с проверкой остатка) |
| **PUT** | **`/price-update/{item_id}`** | **изменить цену за единицу — по сути построчная скидка** |
| **PUT** | **`/discount-percent-update/{item_id}`** | **та же скидка, но в %  от `original_price`** |
| DELETE | `/cart-remove/{item_id}` | убрать позицию |
| PUT | `/update-discount` | скидка на всю корзину (`flat`/`percent`) |
| POST/DELETE | `/coupon-discount` | применить/снять купон |
| POST | `/hold` | отложить текущую корзину, открыть новую |
| GET | `/order/view-hold-orders` | список отложенных корзин |
| PUT | `/order/resume/{cart_id}` | вернуть отложенную корзину как текущую |
| DELETE | `/order/cancel-order/{cart_id}` | удалить отложенную корзину |
| POST | `/order/order-place` | оформить заказ (см. ниже) |
| GET | `/returns/receipt/{order_id}` | найти чек по id для возврата |
| GET | `/returns/search-product` | найти чеки по товару |
| POST | `/returns/process` | оформить возврат (весь чек или отдельные позиции) |

`PUT /price-update/{item_id}` — `PosService.update_item_price(seller_id, item_id,
price, owner_type)`: `price < 0` → ошибка, иначе `pos_cart_repository.update_item(
item, {"price": round(price, 2)})`. Это единственная правка, нужная для
построчной скидки — пересчёт итогов происходит сам.

### Оформление заказа — `PosService.place_order`

1. Для `owner_type == "admin"` резолвится `warehouse_id` из `AdminScope.active_warehouse_id`
   **до** проверки остатков (не после) — остаток проверяется **по конкретному складу**,
   не по агрегату товара.
2. `payment_method` ∈ `cash_on_delivery | card_terminal | mixed`. Для `mixed`
   обязателен `cash_amount` (0..order_amount) — сервер сам считает долю карты как
   остаток от авторитетного итога заказа, клиентской card_amount не доверяет.
3. Создаётся `Order` (`order_type="POS"`, `order_status="delivered"`,
   `payment_status="paid"` сразу), с `created_by_admin_id` = кассир.
4. Списание остатка: `admin` → со склада (`warehouse_repository.adjust_stock`) +
   пересинк агрегата товара; `seller` → глобальный остаток продавца.
5. Если `order_cash_amount > 0` → `cash_register_service.record_cash_sale(...)`
   на кассу `warehouse` (admin) или `seller` (seller), с `created_by_admin_id`.
6. Корзина очищается и удаляется.

### Возврат — `PosReturnService.process_return` (`app/backend/app/services/pos_return_service.py`)

Находит чек (с проверкой scope склада для admin), без `items` — возвращает ВСЁ
невозвращённое по каждой позиции чека; с `items` — только указанные
`(order_detail_id, quantity)`. Пишет `returned_qty`, возвращает остаток на склад,
кредитует кассу обратным движением через `cash_register_service.record_refund`.

### Офлайн-синк (desktop/mobile могут торговать без связи)

`POST /api/v1/admin/pos/sync-offline-sales` → `PosService.sync_offline_sales`.
Каждое действие ключуется клиентским `client_action_id` — повторная отправка той
же пачки не создаёт вторую продажу (есть и доп. защита по `order_group_id =
f"pos-offline-{client_action_id}"` на случай краша между записью заказа и логом
синка). Остаток форсированно списывается (может уйти в минус — помечается на
сверку).

Принимает ЛЮБОЙ способ оплаты (`cash_on_delivery`/`card_terminal`/`mixed`) —
раньше принимал только `cash_on_delivery`, всё остальное отклонялось с ошибкой
"Офлайн-продажа доступна только с оплатой наличными" (чинили, когда
`pos_desktop` стал ставить в офлайн-очередь продажи с ЛЮБЫМ способом оплаты,
не только нал). Разбивка `cash_amount`/`card_amount` та же, что у `place_order`:
- `card_terminal` → `cash_amount=0`, `card_amount=order_amount`.
- `mixed` → обязателен `cash_amount` (0..order_amount) В ACTION'е, `card_amount`
  = остаток; без валидного `cash_amount` это КОНКРЕТНОЕ действие отклоняется
  (`error` в ответе, `order_id: null`), остальные действия в пачке
  синхронизируются как обычно.
- `cash_on_delivery` → как раньше, весь `order_amount` в кассу.

Кассу кредитует ТОЛЬКО кэш-часть (`record_cash_sale`), карточная часть только
логируется (`record_card_sale`, раздел 2) — тот же сплит, что у `place_order`.

### Веб UI — `app/frontend/src/views/admin/pos/AdminPos.vue`

- Строка позиции корзины: миниатюра, название/код/вариант, **поле количества**
  (`input type=number`, `@change="updateQuantity"`), **поле цены за единицу**
  (`input type=number step=0.01`, `@change="updatePrice"` → `PUT /price-update/{id}`),
  сумма строки (`price*qty`), кнопка удалить.
- Над списком — заголовок колонок: "Кол-во" / "Цена/ед." / "Сумма" (добавлено,
  чтобы не путать поля на вид).
- Общая скидка на корзину, купон, способ оплаты (cash/card/mixed с полем
  "наличными получено" → авторасчёт сдачи/доли карты).

### Цветные бейджи способа оплаты (конвенция, веб)

Везде, где показывается способ оплаты (список заказов `OrderList.vue`, деталь
заказа `OrderDetail.vue`, история операций кассы `CashRegisterDetail.vue`) —
цветной бейдж вместо простого текста, чтобы отличать нал/карту "не вчитываясь":
зелёный (`success`) = наличные/`cash_on_delivery`, синий (`primary`) = карта/
`card_terminal`, остальные способы — нейтральный/другой цвет. В
`orderStatus.js`: `PAYMENT_METHOD_COLORS`/`paymentMethodColor`/
`paymentMethodBadgeClass` (тот же паттерн, что уже был у статуса заказа/оплаты).
Для кассы (`cash`/`card`, двузначный набор) — отдельный, более короткий
маппинг прямо в `CashRegisterDetail.vue` (не делить код ради двух строк).

---

## 5. Заказы (веб-заказы, не только POS) — складская привязка в отчётах

- `Order.created_by_admin_id` — кто оформил (POS-кассир; для веб-заказов 0).
- `order_service.update_status`: когда заказ переходит из неоплаченного в
  `delivered` при `payment_method == cash_on_delivery` (курьер принёс нал) —
  сервер сам ставит `cash_amount`/`card_amount` и кредитует
  `cash_register_service.record_cash_sale` на склад заказа — раньше такие продажи
  вообще не попадали ни в одну кассу.
- `order_repository.get_warehouse_pos_summary` / `get_warehouse_cost_of_goods` —
  больше не фильтруют `order_type == "POS"`, считают ЛЮБОЙ тип заказа, выполненный
  со склада — иначе отчёт по складу не включал обычные веб-заказы, доставленные
  с него.
- Отчёт по финансам (веб) считает конкретные склады отдельно + онлайн-оплату и
  терминал по всем складам вместе — чтобы не было сумм без привязки.

---

## 6. Смены — уже реализовано в pos_desktop

В отличие от остальных разделов этого файла, фича смен в pos_desktop **уже
портирована** (коммит `c3bcf45`, "POS: shifts, redesigned checkout, per-item
price edit") — описано здесь как пример того, как остальные фичи должны
портироваться 1:1.

- `lib/features/shift/shift_repository.dart` — тонкая обёртка над
  `/admin/shifts/*`, без переименования полей:
  - `ShiftStatus.fromJson` читает `open`, `shift.started_at`, `shift.warehouse_name`,
    `today_wage`, `commission_amount`, `today_sales`, `applicable_percent` —
    ровно то же, что отдаёт `GET /status`. `earnedToday` = `todayWage + commissionAmount`.
  - `ShiftPayout.fromJson` читает `wage_amount`, `commission_amount`,
    `total_amount`, `applicable_percent` — общее для `GET /payout-preview` и
    `POST /finish-work`.
  - `start({warehouseId})` → `POST /start` (`warehouse_id: null` если склад
    единственный назначенный — сервер сам резолвит).
  - `end()` → `POST /end`; `payoutPreview()` → `GET /payout-preview`;
    `finishWork()` → `POST /finish-work`.
  - `warehouses()` → `GET /admin/warehouses?limit=100`, для пикера склада при
    старте смены, если у админа 0 или 2+ назначенных складов.

- `lib/features/shift/shift_bar.dart`:
  - `ShiftController extends ChangeNotifier` — общий источник правды для
    `ShiftBar` и POS-экрана (`blocksSales` = `true`, когда сервер подтвердил,
    что смены нет — пока статус неизвестен (офлайн), продажи не блокируются,
    т.к. офлайн-продажи должны продолжать работать).
  - `ShiftBar` — полоска под аппбаром: индикатор открыта/закрыта, название
    склада, таймер отработанного времени (тикает каждую секунду локально,
    плюс реальный опрос статуса раз в минуту), "Заработано сегодня"
    (`earnedToday`), кнопки "Начать смену"/"Завершить смену".
  - Старт смены: если назначен ровно 1 склад — без пикера; если 0 или 2+ —
    показывается `SimpleDialog` с выбором склада (фильтруется по
    `warehouseIds` админа, если он не безлимитный).
  - Завершение смены — **тот же порядок, что в вебе**: сначала
    `POST /end` (здесь бэк начисляет ЗП за смену), потом сразу
    `GET /payout-preview` и диалог `_PayoutDialog` с разбивкой
    "ЗП за смены" / "Комиссия с продаж (N%)" / "Итого к выдаче", кнопки
    "Выдать позже" / "Выдать наличными" → `finishWork()`.
  - Если смену закрыли, но выплату отложили ("Выдать позже") —
    `ShiftController.refresh()` подтягивает `payoutPreview()` заново и
    показывает "К выдаче продавцу: …" в полоске с кнопкой "Выдать ЗП",
    пока не нажмут её.
  - POS-экран блокирует продажу (`_shiftBlocksSales`), если нет открытой
    смены — соответствует бэкенд-инварианту "каждая продажа обязана быть
    привязана к складу активной смены" из раздела 1.

Не портировано (пока не нужно для pos_desktop): история выплат супер-админа
(`GET /payouts/recent`) — это экран супер-админа, в вебе (`PayoutsQueue.vue`,
только просмотр), не кассира. Старый `/payouts/{id}/confirm-payout`
эндпоинт УДАЛЁН — кассир сам "забирает" ЗП+комиссию из кассы при закрытии
смены (`finish_work`, см. раздел 3), подтверждать больше нечего. Для
pos_desktop ничего не меняется: `_issuePayout()`/`finishWork()` в
`shift_bar.dart` как звали `POST /finish-work`, так и зовут — просто теперь
тот же вызов СРАЗУ списывает кассу склада, вместо того чтобы ждать, пока
супер-админ отдельно подтвердит на вебе.

Правило "ставка только за первую смену в день" (см. раздел 3) ничего в
pos_desktop не меняет — `shift_repository.dart`/`shift_bar.dart` читают те же
поля (`today_wage`, `wage_amount`, и т.д.) по тем же именам, бэк сам решает,
сколько начислить. Если у продавца открыта вторая смена за день — `ShiftBar`
просто покажет меньшую сумму в "Заработано сегодня"/диалоге выплаты, без
какого-либо кода под это.

---

## 7. Чеки — что в них есть и как формируются

Печать чека НЕ отдельный бэкенд-эндпоинт — это чисто клиентская сборка из данных,
которые уже есть в ответе `place_order`/текущей корзины. Два уже существующих
клиента собирают один и тот же набор данных по-разному (веб печатает HTML в
браузере, pos_desktop шлёт сырые ESC/POS-байты на термопринтер) — ниже оба,
плюс что именно из бэкенда для этого берётся.

### Откуда берутся данные

1. **Корзина ДО оформления заказа** (`GET /cart`/любая мутация корзины,
   `_build_cart_dict` в `pos_service.py`) — нужно снэпшотить её ПЕРЕД вызовом
   `POST /order/order-place`, потому что `place_order` в конце очищает и удаляет
   корзину:
   - `items[]`: `product_name`, `product_code`, `variant`, `quantity`, `price`
     (текущая цена за единицу), `original_price` (цена при добавлении, см.
     раздел 4), `discount_percent` (вычисляется на лету).
   - `subtotal`, `item_discount` (см. ниже — ВКЛЮЧАЕТ построчные скидки,
     раздел 4), `ext_discount` (скидка на весь чек), `coupon_discount`.
2. **Ответ `place_order`** (`{"order": {...}}`, `_build_order_dict` в
   `order_service.py`) — после заказа:
   - `id` — номер чека.
   - `created_at` — **наивная UTC-строка без таймзоны** (`str(order.created_at)`,
     например `"2026-12-12 11:34:06.123456"`, без `Z`/`+05:00`). Критично: НИ
     ОДИН клиент не должен скармливать её напрямую в `new Date(...)` /
     `DateTime.parse(...)` — оба рантайма тогда трактуют строку как УЖЕ
     локальное время и просто покажут сырое UTC-значение под видом локального
     (кассир в Алматы увидит на 5 часов раньше реального). Правильный паттерн
     (одинаковый в обоих клиентах): явно пометить строку как UTC, потом дать
     рантайму сконвертировать в часовой пояс ТЕКУЩЕГО устройства печати (не
     хардкодить конкретный город):
     - Web: `raw.replace(" ", "T") + "Z"` → `new Date(...)` → `.toLocaleString()`.
     - Dart: `raw.replaceFirst(' ', 'T')`, добавить `Z` если нет уже
       `Z`/`[+-]HH:MM` на конце → `DateTime.tryParse(...)` → `.toLocal()`.
   - `payment_method` — сырая бэкенд-строка (`cash_on_delivery`/`card_terminal`/
     `mixed`), ВСЕГДА переводить на русский перед печатью (см. ниже).
   - `order_amount` — итог (= то, что было `cart.total` на момент оформления).
   - `paid_amount` — сколько ПОЛУЧЕНО наличными (для `mixed` — только наличная
     часть, не вся сумма; для `card_terminal` фактически не используется).
   - `cash_amount` / `card_amount` — разбивка по способу (ненулевые в т.ч. для
     `mixed`).
   - `bring_change_amount` — сдача, выданная наличными.

### Способ оплаты — словарь меток (обязательно переводить)

- Веб: `PAYMENT_METHOD_LABELS` в `app/frontend/src/utils/orderStatus.js` —
  общий словарь на все статусы оплаты в системе (не только POS), `cash_on_delivery`
  → `"Наличными при получении"`, `card_terminal` → `"Оплата картой (терминал)"`,
  `mixed` → `"Смешанная оплата"`.
- pos_desktop: локальный `_paymentMethodLabels` в `receipt_formatter.dart` —
  только 3 ключа, актуальных для POS (`наличными`/`картой`/`смешанная`,
  короче, т.к. место на чеке 32/48 символов). Не нужно импортировать общий
  веб-словарь — для чека специально используется более короткая формулировка.

### Построчная скидка на чеке

Печатается только если `original_price > price` у позиции (см. раздел 4):
- Веб (HTML): старая цена зачёркнута, новая цена рядом, `(-N%)` серым.
- pos_desktop (ESC/POS, plain text, нет зачёркивания в принципе): текстом —
  `2 x 165.00 (было 220.00, -25%) = 330.00`.

### Сводка под списком позиций

Единообразно в обоих клиентах, только показывать строку если сумма > 0:
```
Подытог               = cart.subtotal
Скидка на товары       = cart.item_discount   (если > 0)
Скидка на чек          = cart.ext_discount    (если > 0; веб называет её так же)
Купон                  = cart.coupon_discount  (если > 0)
Итого                  = order.order_amount   (жирным)
Оплата                 = переведённая метка способа оплаты
```

### Строка оплаты/сдачи (добавлено после основного релиза фичи)

- `payment_method == "mixed"` → всегда печатать `Наличными: cash_amount` и
  `Картой: card_amount` отдельными строками.
- Если `cash_amount > 0` (т.е. была наличная составляющая — чистый нал ИЛИ
  наличная часть mixed) → `Получено наличными: paid_amount`.
- Если `bring_change_amount > 0` → `Сдача: bring_change_amount`.
- Для чистого `card_terminal` ничего из этого не печатается (весь нал = 0).

### Реализация — веб (`app/frontend/src/views/admin/pos/AdminPos.vue`)

- `placeOrder(payment)` снэпшотит `soldItems` (из `this.cart.items`, включая
  `original_price`/`discount_percent`) и `cartSummary` (`subtotal`,
  `item_discount` как `itemDiscount`, `ext_discount` как `extDiscount`,
  `coupon_discount` как `couponDiscount`) **ДО** вызова `POST /order/order-place`
  — после ответа зовёт `printReceipt(data.order, soldItems, cartSummary)`.
- `printReceipt(order, items, cartSummary)` — открывает `window.open(...)`,
  пишет HTML-документ (моноширинный шрифт, ширина 280px — под визуальную
  имитацию чековой ленты в браузерном окне печати) и зовёт `win.print()`.
  Это НЕ термопринтер — обычный диалог печати браузера/ОС, печатает куда
  угодно, включая виртуальный PDF-принтер. Управляется флагом настройки
  `pos_receipt_settings.web_print_enabled` (`this.webPrintEnabled`) — если
  `false`, `printReceipt` сразу выходит, ничего не печатая.
- Вспомогательная `parseServerDate(raw)` в `<script>` — ровно паттерн выше
  (replace+Z), общая для чека и для `ShiftElapsedLabel.vue`'s аналогичной
  проблемы (раздел про смены).

### Реализация — pos_desktop (термопринтер, ESC/POS)

Три файла в `lib/features/receipt/`:

- **`receipt_data.dart`** — чистые модели, без логики:
  - `ReceiptLine(name, quantity, unitPrice, originalPrice?, discountPercent?)`,
    `hasItemDiscount` = `originalPrice != null && originalPrice! > unitPrice`.
  - `ReceiptData(shopName, shopAddress?, shopPhone?, items, discount, total,
    paymentMethod, cashAmount?, cardAmount?, paidAmount?, changeAmount?,
    receiptNumber, timestamp)` — вместо одного `discount` теперь та же
    разбивка, что и в вебе: `cartSubtotal` / `itemDiscount` / `extDiscount` /
    `couponDiscount` (строки "Скидка на товары" / "Скидка на чек" / "Купон",
    каждая только если > 0); `timestamp` — уже готовый `DateTime` в МЕСТНОМ
    времени устройства (конвертация делается ДО создания `ReceiptData`, не внутри).
  - `subtotal` — геттер, сумма `lineTotal` по всем строкам.
- **`receipt_formatter.dart`** — `buildReceiptLines(data, {charsPerLine})` →
  `List<String>`: шапка (название/адрес/телефон магазина) → дата+время+номер
  чека → позиции (с "было X, -N%" если скидка) → подытог/скидка/итого →
  оплата (с веткой `mixed` отдельно) → получено/сдача. `charsPerLineForPaperWidth`
  мапит 58мм→32 символа, 80мм(и больше)→48 — грубая оценка для среднестатистического
  шрифта китайских ESC/POS-клонов, не гарантия для каждой модели.
  `buildReceiptBytes(data, {paperWidthMm})` оборачивает текст в ESC/POS: `ESC @`
  (инициализация) + CP866-байты текста (см. `core/printer/cp866.dart` — обычные
  дешёвые принтеры не понимают UTF-8, нужна кодовая страница) + `GS V 0` (полная
  отрезка).
- **`receipt_printer_service.dart`** — `ReceiptPrinterService.printReceipt(...)`:
  читает сохранённые локально (secure storage) имя принтера + ширину бумаги
  (`loadPrinterSettings`), читает закэшированный `GET /config` (имя/адрес/телефон
  магазина из `general`, допустимые ширины бумаги из `pos_receipt_settings`),
  собирает `ReceiptData`, зовёт `PrinterBackend.printRaw(...)`. **Никогда не
  бросает** — если принтер не настроен или печать упала, тихо возвращает
  `false`: печать чека не должна откатывать/блокировать уже состоявшуюся продажу.
  `timestamp` — опциональный параметр, по умолчанию `DateTime.now()` (это
  осознанно верно для офлайн-продажи — там ещё нет серверного заказа/времени,
  значит печатаем момент фактической продажи на устройстве).

Точка вызова — `lib/features/pos/pos_screen.dart`:
- `_checkout()` после онлайн `_repo.placeOrder(...)` достаёт из ответа
  `result['order']['id']` (номер чека) И `result['order']['created_at']`
  (`orderCreatedAt`), передаёт оба в `_printReceipt(...)`.
- `_printReceipt(...)` строит `List<ReceiptLine>` из `_CartLine` (тех же
  объектов, что рисуют экран корзины — те же `originalPrice`/`discountPercent`,
  никакого отдельного маппинга для чека не придумывается), считает `discount`
  как сумму `item_discount + ext_discount + coupon_discount` из снэпшота
  корзины (здесь, в отличие от веба, это ОДНО число — печатается одной строкой
  "Скидка:"), и парсит `orderCreatedAt` через приватный `_parseServerUtc(raw)`
  (тот же replace+Z паттерн) → `.toLocal()` → передаёт как `timestamp`. Для
  офлайн-продажи `orderCreatedAt` остаётся `null`, `timestamp` не передаётся —
  срабатывает дефолт `DateTime.now()` внутри сервиса.

### admin_mobile — чеков пока нет

В `admin_mobile` POS-экран (`lib/features/pos/pos_screen.dart`) вообще не
печатает и не показывает чек — после оформления просто `SnackBar`. Если эту
фичу туда понесут, портировать нужно по образцу pos_desktop (тот же набор
полей выше), а не веба — admin_mobile это телефон/планшет кассира, не десктоп
с браузерной печатью.

---

## 8. Чеклист при портировании в pos_desktop

Когда берём очередную фичу отсюда в pos_desktop:

1. Эндпоинт тот же (`/admin/pos/*`, `/admin/shifts/*`, `/admin/cash-register/*`) —
   никаких новых бэкенд-полей/роутов не придумывать, они уже есть.
2. Повторить ИМЕНА полей ответа 1:1 (`today_wage`, `wage_amount`,
   `applicable_percent`, `accrued_wage`, и т.д.) — веб и admin_mobile их уже
   используют без переименования, расхождение здесь — частый источник багов
   "показывает 0, хотя бэк отдаёт верно".
3. Если фича требует новой бэкенд-логики — она описывается здесь ПЕРЕД тем, как
   писать Flutter-код, а не выводится из UI веба.

---

## 9. pos_desktop — что приведено к общему стандарту

- **Чек** (раздел 7): сводка `Подытог / Скидка на товары / Скидка на чек / Купон /
  Итого / Оплата: <метка>`, затем `Наличными`/`Картой` (только mixed),
  `Получено наличными: paid_amount` (если `cash_amount > 0`), `Сдача:
  bring_change_amount`. Итоги и разбивка оплаты берутся из `order` ответа
  `order-place`, позиции и скидки — из снэпшота корзины до оформления; для
  офлайн-продажи — из того, что кассир ввёл в диалоге оплаты.
- **Корзина** (раздел 4): добавлены `PUT /update-discount` (скидка на весь чек,
  `flat`/`percent`, 0 — убрать) и `POST/DELETE /coupon-discount`. Итоги на экране
  показываются той же разбивкой, что и на чеке.
- **Касса** (раздел 2): статус `rejected` (не `denied`), категория "другое"
  требует комментарий ещё на клиенте, ошибки показывают `message`/`detail` бэка.
- **Выплата ЗП** (раздел 3) — **ИСПРАВЛЕНО в pos_desktop**: после `finish-work`
  диалог «Смена закрыта» пишет «Сумма уже списана из кассы склада — заберите
  наличные из кассы сейчас.» Ниже — исходное описание проблемы: было верно до
  изменения бэка "ставка раз в день / выплата сразу при закрытии смены".
  Сейчас `finish-work` создаёт `AdminPayout` СРАЗУ `is_paid=True` И сам же
  списывает кассу (`record_payout`) — никакого подтверждения старшим
  администратором больше нет, это чисто информационная history
  (`GET /payouts/recent`, раздел 3). Текст в
  `lib/features/shift/shift_bar.dart:402` ("Наличные выдаются из кассы
  склада после подтверждения старшим администратором.") **фактически
  неверен** и вводит кассира в заблуждение — касса уже списана В МОМЕНТ
  закрытия смены, ждать подтверждения не нужно. Поправить на что-то вроде
  "Наличные уже списаны из кассы склада — выдайте их продавцу сейчас."
  (Запрос на ВЫДАЧУ/инкассацию — другая, не затронутая фича, её текст в
  `cash_register_screen.dart` про "ждёт подтверждения старшим
  администратором" по-прежнему верен.)
- **PIN** — строго 4 цифры, автосабмит на 4-й, ввод с физической клавиатуры
  (верхний ряд и numpad в любой раскладке, Backspace/Delete, Esc — назад).
- Не портировано: `change-customer` / `customer/add`, `quick-products` (в вебе
  `AdminPos.vue` по этому документу не описаны).

---

## 10. pos_desktop — офлайн-режим (local-first)

Касса должна работать без связи с сервером: всё, что сделано офлайн, сначала
пишется в локальную SQLite-базу (drift, schema v2) и удаляется оттуда только
после того, как сервер это принял. Переживает перезапуск приложения.

### Что считается «офлайн»

`ConnectivityService`: онлайн = сетевой интерфейс поднят **и** сервер отвечает.
`ApiClient` после каждого запроса сообщает, был ли ответ (любой статус = сервер
доступен) или ошибка соединения/таймаут (= недоступен). Пока сервер недоступен,
раз в 15 с идёт проба `GET /config`; первый успех переключает в онлайн и
запускает синхронизацию. Таймауты Dio: connect 6 с, send/receive 20 с.

### Локальные таблицы

| Таблица | Что хранит |
|---|---|
| `OutboxSale` (+`admin_id`, `last_error`) | офлайн-продажи → `POST /admin/pos/sync-offline-sales` |
| `OutboxShiftEvent` | начало/конец смены офлайн: `admin_id`, `type` (`start`/`end`), `warehouse_id`, `occurred_at` |
| `LocalKv` | офлайн-корзина (`pos.offline_cart.<admin_id>`), последний статус смены (`shift.<admin_id>`), кэш складов |

### Порядок синхронизации (`SyncEngine`)

По каждому админу отдельно, строго по времени: `start` → продажи этой смены →
`end`. Порядок важен: бэк привязывает продажу к складу **открытой на момент
синка** смены админа (раздел 1), значит продажи должны дойти до сервера, пока
смена там ещё открыта. Каждый админ синхронизируется **своей** сессией
(`ApiClient.requestAs` — per-admin refresh token), чтобы продажа не записалась
на того, кто сейчас залогинен на кассе.

- Принятая продажа удаляется из `OutboxSale`; продажа с отрицательным остатком
  (`resulting_stock < 0`) остаётся (synced) для баннера «требует внимания».
- Отклонённое событие смены: клиент смотрит `GET /shifts/status` — если смена
  уже в нужном состоянии (открыта для `start`, закрыта для `end`), событие
  считается выполненным; иначе остаётся в очереди с `last_error`, и более
  поздние действия этого админа не отправляются (чтобы не нарушить порядок).
- «Завершить смену» сначала пытается синхронизировать очередь; если у админа
  что-то осталось неотправленным — `end` ставится в очередь ПОСЛЕ этого, а не
  отправляется сразу.
- Триггеры: сервер снова доступен, повтор раз в 30 с пока очередь не пуста,
  кнопка «Синхронизация» в левой панели, сразу после офлайн-продажи.

### Офлайн-вход

После онлайн-входа по PIN локально сохраняется argon2-хеш PIN, профиль
(имя, права, склады) и refresh token этого админа. Без связи PIN проверяется
по хешу и активируется сохранённая сессия админа; когда сервер вернётся,
`ApiClient` обновит access token его refresh token’ом.

### Корзина

Без связи заказ ведётся в офлайн-корзине (`LocalKv`). Если связь пропала при
непустой серверной корзине — её строки переносятся в офлайн-корзину, а их id
запоминаются и удаляются с сервера при восстановлении связи (иначе их можно
было бы продать второй раз). Когда связь вернулась, офлайн-корзина переносится
обратно в серверную (`add-to-cart` + `price-update`), чтобы заказ можно было
оформить с купоном/скидкой на чек. Офлайн доступны **все способы оплаты**
(терминал работает со своей связью): продажа ставится в очередь с
`payment_method`, `paid_amount`, `cash_amount`, `card_amount`, `change_amount`.
`order-place`, упавший на ошибке соединения ДО отправки (connectionError /
connectTimeout), превращается в офлайн-продажу; потерянный ОТВЕТ — нет (заказ
мог быть создан).

### Что нужно от бэкенда (пока не реализовано на сервере)

1. **`POST /admin/shifts/start` и `/end` — принимать `occurred_at`** (ISO-8601,
   UTC) и `client_action_id`. Клиент их уже отправляет; сейчас сервер их
   игнорирует и ставит время прихода синка — смена, начатая офлайн в 9:00 и
   синхронизированная в 15:00, на сервере начнётся в 15:00 (неверная почасовая
   ЗП). `client_action_id` — для идемпотентности повторной отправки.
2. ~~`sync-offline-sales` — принимать `card_terminal` и `mixed`~~ — **СДЕЛАНО**
   (см. раздел 4 "Офлайн-синк"): сервер принимает `payment_method` ∈
   `cash_on_delivery|card_terminal|mixed`, `cash_amount`/`card_amount`/
   `change_amount`, тот же сплит кассы, что у `order-place` (нал двигает
   баланс, карта только логируется). Клиентский payload менять не нужно —
   он уже шлёт ровно эти поля.
3. **`sync-offline-sales` не использует `occurred_at` ВООБЩЕ** — схема
   (`PosOfflineSyncAction.occurred_at`) его принимает, но нигде не читает:
   `Order.created_at` получает `server_default=func.now()` (момент синка),
   не момент реальной офлайн-продажи. Чек офлайн-продажи (раздел 7) из-за
   этого печатает правильное время (берёт `DateTime.now()` на устройстве в
   момент самой продажи, не ждёт синка), а вот в отчётах/истории заказов на
   вебе и в кассе (`created_at` заказа) время будет "когда долетело до
   сервера", не "когда реально продали". Склад/кассу тоже берёт по
   ОТКРЫТОЙ СЕЙЧАС смене, не по смене, открытой на момент `occurred_at` —
   при правильном порядке синка (раздел 10 выше) обычно совпадает, но
   надёжнее было бы резолвить и то, и то по `occurred_at`.

### Остаток товара в поиске

Показывается остаток **склада текущей смены** (`WarehouseStockCache` из
`GET /admin/warehouses/{id}/offline-catalog`, по вариантам) минус ещё не
отправленные офлайн-продажи; если товара нет в кэше склада — значение из
поиска/каталога. Кэш обновляется после каждой синхронизации, через ~5 с после
продажи и раз в 5 минут.

---

## 11. Касса и отчёты — полный разбор (бэк + веб) и что доделать в pos_desktop/admin_mobile

Касса (раздел 2) и отчёт по финансам склада в pos_desktop и admin_mobile
**уже реализованы, довольно полно** — это не фича с нуля, как было с чеками
или сменами. Здесь — сверка с вебом 1:1 и конкретные оставшиеся расхождения.

### Веб — `app/frontend/src/views/admin/cash-register/CashRegisterDetail.vue`

Полная страница кассы одного владельца (`warehouse`/`seller`):

1. **Карточка "Финансы склада"** (только для `owner_type === "warehouse"`,
   значит не для продавца-seller) — выбор периода (`today`/`yesterday`/
   `week`/`month`/`year`/`custom` с двумя `<input type="date">`), вызывает
   `GET /admin/dashboard/warehouse-finance/{warehouse_id}?period=...`.
   Карточки: Наличными (`cash_total`), Картой (`card_total`), Выручка
   (`revenue`), Себестоимость (`cost_of_goods`), Зарплата выплачена
   (`wages_paid`), **Инкассация** (`other_withdrawals`, с подсказкой
   "не влияет на чистую прибыль ниже" — название и подсказка добавлены
   НЕДАВНО, см. ниже), Заказов (`order_count`), Чистая прибыль (`net_profit`,
   зелёным/красным по знаку).
2. **Карточка "Текущий остаток"** — просто `register.balance`.
3. **Карточка "Пересчёт остатка"** (только если есть право
   `cash_register_recount`) — форма `new_balance`+`note` →
   `POST /{owner_type}/{owner_id}/recount`, результат показывает
   `"Недостача: X"`/`"Излишек: X"` цветом (красный/зелёный) под формой.
4. **Карточка "Заявка на списание"** — форма `amount`+`category`
   (инкассация/другое, "другое" требует комментарий)+`comment` →
   `POST /{owner_type}/{owner_id}/withdrawals`.
5. **Таблица "История операций"** — `GET /{owner_type}/{owner_id}/transactions`
   (пагинация). Колонки: Дата, Тип (`typeLabel`), **Способ оплаты** (цветной
   бейдж — ДОБАВЛЕНО НЕДАВНО, см. ниже), Сумма, Статус (цветной бейдж), Кто
   внёс, Комментарий, Кто решил.

### Недавние изменения на вебе, которых НЕТ в pos_desktop/admin_mobile

**1. Колонка "Способ оплаты" с цветным бейджем в истории операций.**
Каждая `CashRegisterTransaction` теперь несёт `payment_method` (`"cash"`
почти всегда, `"card"` — для карточной части продажи, см. раздел 2). На
вебе — зелёный бейдж "Наличные" / синий "Картой"
(`CashRegisterDetail.vue`: локальные `PAYMENT_METHOD_LABELS`/
`PAYMENT_METHOD_BADGE_CLASSES`, не общий `orderStatus.js` — тот для статуса
ЗАКАЗА, тут только 2 значения, проще держать рядом с компонентом).

- **pos_desktop** — **СДЕЛАНО**: `paymentMethodBadge()` в
  `cash_register_screen.dart` — зелёный бейдж «Наличные» / синий «Картой»
  рядом с суммой каждой операции (`payment_method` отсутствует → `cash`).
  Было: (`lib/features/cash_register/cash_register_screen.dart`,
  список операций вокруг строки 244-256): `ListTile` строит заголовок из
  `_typeLabels[txn['type']]` + сумма + статус — `txn['payment_method']`
  нигде не читается и не показывается. Нужно добавить так же, как уже
  сделано для чека (раздел 7) и для заказов на вебе: зелёный текст/чип
  "нал", синий "карта" рядом с суммой (или отдельным `leading`/`trailing`
  виджетом в `ListTile`).
- **admin_mobile** (`lib/features/cash_register/cash_register_screen.dart`) —
  та же история: `_typeLabels` есть, `payment_method` не читается нигде.
  Тот же фикс.

**2. "Прочие списания" → "Инкассация", `net_profit` больше НЕ вычитает
инкассацию.** Бэк (`get_warehouse_finance_report`) теперь считает
`net_profit = revenue - cost_of_goods - wages_paid` (инкассация исключена —
это не расход, деньги физически переданы бизнесу, не потеряны). Веб
переименовал ярлык "Прочие списания" → "Инкассация" с подсказкой.

- **admin_mobile** (`cash_register_screen.dart`, `stat('Прочие списания',
  report['other_withdrawals'])`) — ярлык ещё старый, при этом ЦИФРА уже
  правильная (бэк её не считает в `net_profit` независимо от клиента) —
  это чисто текстовое расхождение с вебом, не баг в данных. Переименовать
  в "Инкассация" для единообразия.
- **pos_desktop** уже пишет `'Инкассация (одобрено)'` — тут всё в порядке,
  ничего менять не нужно.

**3. Устаревший текст про подтверждение выплаты старшим администратором** —
уже описано в разделе 9 выше (`shift_bar.dart:402`) — не про кассу/отчёт
напрямую, но в том же контексте: касса списывается сразу, никто больше не
"подтверждает" выплату ЗП.

### Что уже сделано правильно, трогать не нужно

- `pos_desktop` сознательно скрывает `cost_of_goods`/`net_profit` от
  кассира на терминале (комментарий в коде: "management-only figures") —
  это осознанное решение по правам доступа на экране кассира, не пробел.
  `admin_mobile` их показывает — видимо, admin_mobile открыт не только
  кассирам. Не унифицировать без явного запроса — это разные роли экрана.
- История выплат (`GET /payouts/recent`, раздел 3) — только для веба,
  экран супер-админа, не кассира; ни в одном Flutter-клиенте не нужна (уже
  зафиксировано в разделе 6).
- `recount`/`withdrawal` диалоги с "было/стало" в обоих Flutter-клиентах уже
  1:1 с вебом (см. `_recount()`/`_requestWithdrawal()` в
  `cash_register_screen.dart` каждого приложения).

### Синхронизация в обе стороны (загрузка с сервера)

`SyncEngine.refreshCatalog()` — «вторая половина» синка, выполняется после
отправки очереди (кнопка «Синхронизировать сейчас», возврат связи, раз в 5 мин,
через 5 с после продажи, при открытии/смене склада смены):

- `GET /admin/products/offline-catalog` → `ProductCache` (товары, цены);
- `GET /admin/warehouses/{склад смены}/offline-catalog` → `WarehouseStockCache`;
- `GET /admin/pos/quick-products`, `/admin/cash-register/mine` + касса склада,
  `/admin/dashboard/warehouse-finance/{склад}?period=today`, `/config` —
  через кэш ответов `ApiClient`.

Кэш ответов `ApiClient.get`: для «только чтение» эндпоинтов (быстрые товары,
касса, отчёты, список складов, `/config`) каждый успешный ответ сохраняется в
`LocalKv` (ключ: админ + путь + query); без связи возвращается сохранённый
ответ с полем `_offline_cached_at` — экран кассы показывает «Нет связи —
показаны сохранённые данные на ДД.ММ ЧЧ:ММ». Корзина/заказы НЕ кэшируются —
у них свой офлайн-поток.

Офлайн-поиск по `ProductCache` — без учёта регистра в Dart (SQLite `LIKE`
сворачивает регистр только у латиницы), все слова запроса должны встретиться
в названии или коде.

Кнопка «Выйти из аккаунта» убрана — на кассе только «Сменить сотрудника».

---

## 12. pos_desktop — печать чеков растром

Чек печатается **картинкой** (ESC/POS `GS v 0`), а не текстом. Текстовый
режим зависел от кодовой страницы принтера: дешёвые 58 мм принтеры (POS-58 и
клоны) по умолчанию в китайской/PC437 таблице, и CP866-кириллица печаталась
кракозябрами; номер таблицы CP866 (`ESC t n`) у разных прошивок разный.

- `buildReceiptLines` — текст чека, уже перенесённый по словам под ширину
  (32 символа на 58 мм, 48 на 80 мм), суммы выровнены вправо; скидка товара —
  отдельной строкой «скидка 10% (было 2500.00)».
- `renderReceiptBitmap` — рисует строки моноширинным Consolas (есть в любой
  Windows, с кириллицей) в 1-битную картинку шириной печатной области:
  384 точки (58 мм) / 576 (80 мм); шапка и «Итого» — жирным.
- `buildReceiptBytes` — `ESC @`, картинка полосами по 128 строк `GS v 0`,
  подача `ESC d 4`, отрезка `GS V 0`.
- В «Настройках принтера чеков» — кнопка «Пробная печать».

---

## 13. pos_desktop — «сначала локально» (медленный интернет)

Касса не ждёт сервер в рабочих действиях:

- **Поиск** сначала по локальному каталогу (`ProductCache` + остатки склада
  смены) — мгновенно; точный штрихкод добавляется сразу, без сервера. Затем, если
  связь есть, `search-product` в фоне: результат заменяет список, только если
  запрос не изменился.
- **Новый заказ** собирается в локальной корзине (добавление, кол-во, цена, %).
  Серверная корзина используется, только когда заказ уже там: возобновлённый
  отложенный заказ, или кассир нажал «Скидка на чек» / «Купон» / «Отложить» —
  эти функции есть только на сервере, локальный заказ переносится туда
  (`add-to-cart` + `price-update`).
- **Оформление** локального заказа: продажа пишется в `OutboxSale` и сразу
  отправляется `sync-offline-sales` в фоне (любой способ оплаты).
- **Чек**: сквозной номер чека кассы (`LocalKv receipt.counter`), без «офлайн».
  «Заказ №» — id заказа на сервере: `SyncEngine.orderIdFor()` ждёт его до 4 с;
  не успел — чек печатается без этой строки. Зарезервировать номер заказа
  заранее бэкенд не умеет (нет такого эндпоинта; id — автоинкремент при
  создании заказа).

Отличие от `order-place`: `sync-offline-sales` не отклоняет продажу при
нехватке остатка, а списывает в минус и помечает на сверку. Касса показывает
остаток склада смены в поиске, но не блокирует продажу.
