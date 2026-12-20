-- A code typed after it expired says so (owner, 20 Dec 2026: late viewers got «Cod greșit sau expirat.»).
-- claim_code returns 'code_expired' when no live code matches but an earlier code with that word has expired;
-- anything else stays 'bad_code'.
do $$
declare d text; old text; new text;
begin
  d := pg_get_functiondef('public.claim_code(text)'::regprocedure);
  old := $o$  if not found then
    return jsonb_build_object('error', 'bad_code');
  end if;$o$;
  new := $n$  if not found then
    if exists (select 1 from public.secret_codes s where private.code_norm(s.code) = norm and s.expires_at <= now()) then
      return jsonb_build_object('error', 'code_expired');
    end if;
    return jsonb_build_object('error', 'bad_code');
  end if;$n$;
  if (length(d) - length(replace(d, old, ''))) / length(old) <> 1 then raise exception 'claim_code anchor not found exactly once'; end if;
  execute replace(d, old, new);
end $$;
