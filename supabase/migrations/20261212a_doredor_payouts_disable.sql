-- Para çekme kaldırıldı: jetonlar yalnızca uygulama içinde harcanır.
revoke execute on function public.doredor_request_payout(integer, text, text) from authenticated;
revoke execute on function public.doredor_earnings() from authenticated;
