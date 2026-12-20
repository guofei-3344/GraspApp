-- ============================================
-- 管家婆 Lite - 行级权限 (RLS)
-- 目标：用户只能访问自己所属 shop 的数据
-- ============================================

-- 辅助函数：判断当前用户是否属于某 shop
alter table shops        enable row level security;
alter table shop_members enable row level security;
alter table products     enable row level security;
alter table partners     enable row level security;
alter table bills        enable row level security;
alter table bill_items   enable row level security;
alter table stock_logs   enable row level security;

create or replace function is_shop_member(p_shop uuid)
returns boolean as $$
  select exists (
    select 1 from shop_members
    where shop_id = p_shop and user_id = auth.uid()
  );
$$ language sql stable security definer;

-- ---- shops ----
drop policy if exists shops_select on shops;
create policy shops_select on shops for select
  using (is_shop_member(id) or owner_id = auth.uid());

drop policy if exists shops_insert on shops;
create policy shops_insert on shops for insert
  with check (owner_id = auth.uid());

drop policy if exists shops_update on shops;
create policy shops_update on shops for update
  using (owner_id = auth.uid());

-- ---- shop_members ----
drop policy if exists members_select on shop_members;
create policy members_select on shop_members for select
  using (is_shop_member(shop_id) or user_id = auth.uid());

drop policy if exists members_insert on shop_members;
create policy members_insert on shop_members for insert
  with check (user_id = auth.uid() or is_shop_member(shop_id));

-- ---- 通用业务表：products / partners / bills / bill_items / stock_logs ----
drop policy if exists products_all on products;
create policy products_all on products for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));

drop policy if exists partners_all on partners;
create policy partners_all on partners for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));

drop policy if exists bills_all on bills;
create policy bills_all on bills for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));

drop policy if exists bill_items_all on bill_items;
create policy bill_items_all on bill_items for all
  using (exists (select 1 from bills b where b.id = bill_id and is_shop_member(b.shop_id)))
  with check (exists (select 1 from bills b where b.id = bill_id and is_shop_member(b.shop_id)));

drop policy if exists stock_logs_all on stock_logs;
create policy stock_logs_all on stock_logs for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));

-- ---- 新建店铺时自动把自己加为成员 ----
create or replace function fn_shop_created() returns trigger as $$
begin
  insert into shop_members(shop_id, user_id, role)
  values (NEW.id, NEW.owner_id, 'owner')
  on conflict do nothing;
  return NEW;
end;
$$ language plpgsql security definer;

drop trigger if exists trg_shop_created on shops;
create trigger trg_shop_created after insert on shops
  for each row execute function fn_shop_created();
