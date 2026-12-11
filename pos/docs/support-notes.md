# Cashier support notes

Facts support needs when a shop calls. Keep this short; one line per fact.

- Support number currently 01555570885; shown from server config
  support_whatsapp (fallback in BuyWindow) and printed on receipts
  (ReceiptBuilder.SupportLine) — if they ever differ, that is a bug to
  report, not two numbers.
- "نقل بيانات المتجر المحلي" (local data adoption): when a standalone buyer
  becomes a merchant, the cashier offers once to move the old local till data
  into the shop. A "no" writes `adoption.declined` into the shop's data folder
  (`C:\ProgramData\DelwaqtyPos\<shop id>\`). To offer the move again, support
  deletes that file and the next launch asks again; nothing was moved before,
  so the old scope still holds everything.
- "توجد بيانات قديمة على هذا الجهاز لم تُرفع": the app found old flat-layout
  data with an unsynced queue and cannot tell which shop it belongs to. It
  shut down without deleting anything. Support moves or archives that data,
  then the shop can start.
