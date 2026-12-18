-- Applied to "jamesliew-abc's Project" (terfvnsyvtccujglklrq) on 2026-12-18.
-- Adds THBK (THBT / THBK pool, compared with a fixed 1:1 peg) to the pairs the price table accepts.
alter table public.thbt_price_marks drop constraint thbt_price_marks_symbol_check;
alter table public.thbt_price_marks add constraint thbt_price_marks_symbol_check
  check (symbol in ('USDT', 'USDC', 'EURC', 'XSGD', 'AUDD', 'THBK'));
