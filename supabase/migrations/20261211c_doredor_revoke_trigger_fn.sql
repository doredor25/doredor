-- Tetikleyici fonksiyonları doğrudan RPC olarak çağrılamasın.
revoke execute on function public.doredor_on_anon_msg() from public, anon, authenticated;
revoke execute on function public.doredor_order_price() from public, anon, authenticated;
