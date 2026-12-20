-- ============================================
-- 03 店铺扩展：邀请码 + 小票信息字段
-- 在 01_schema.sql / 02_rls.sql 之后执行
-- ============================================

alter table shops add column if not exists invite_code text;
alter table shops add column if not exists phone text;
alter table shops add column if not exists address text;
alter table shops add column if not exists footer_text text default '谢谢惠顾，欢迎再次光临';

alter table shops add column if not exists wechat text;

create unique index if not exists uq_shops_invite on shops(invite_code) where invite_code is not null;

-- 随机 8 位邀请码
create or replace function fn_gen_invite_code() returns text
language plpgsql as $$
declare
  chars text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  res text := '';
  i int;
begin
  for i in 1..8 loop
    res := res || substr(chars, 1 + floor(random() * length(chars))::int, 1);
  end loop;
  return res;
end;
$$;

-- 新建店铺时自动生成邀请码
create or replace function fn_shop_before_insert() returns trigger
language plpgsql as $$
declare
  tries int := 0;
begin
  if new.invite_code is null then
    loop
      new.invite_code := fn_gen_invite_code();
      exit when not exists (select 1 from shops where invite_code = new.invite_code);
      tries := tries + 1;
      exit when tries > 30;
    end loop;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_shop_invite on shops;
create trigger trg_shop_invite before insert on shops
for each row execute function fn_shop_before_insert();

-- 加入店铺：按邀请码自助加入（security definer 绕过 RLS，因为加入前还看不到该店铺）
create or replace function fn_join_shop_by_code(p_code text) returns uuid
language plpgsql security definer as $$
declare
  v_shop uuid;
begin
  select id into v_shop from shops where upper(invite_code) = upper(trim(p_code));
  if v_shop is null then
    raise exception '邀请码无效';
  end if;
  insert into shop_members(shop_id, user_id, role)
  values (v_shop, auth.uid(), 'staff')
  on conflict (shop_id, user_id) do nothing;
  return v_shop;
end;
$$;
