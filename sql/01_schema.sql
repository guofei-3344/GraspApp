-- ============================================
-- 管家婆 Lite - Supabase 建表脚本
-- 在 Supabase Dashboard -> SQL Editor 中整段执行
-- ============================================

-- 1. 店铺（账套）：两个人共享同一个店铺即可
create table if not exists shops (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz default now()
);

-- 2. 店铺成员：谁属于哪个店铺（两个人各一行，role 都是 owner/staff）
create table if not exists shop_members (
  shop_id uuid not null references shops(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'staff',  -- owner / staff
  created_at timestamptz default now(),
  primary key (shop_id, user_id)
);

-- 3. 商品档案
create table if not exists products (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops(id) on delete cascade,
  code text,                          -- 商品编号/货号
  barcode text,                       -- 条码
  name text not null,                 -- 名称
  spec text,                          -- 规格
  unit text default '个',             -- 单位
  category text,                      -- 分类
  purchase_price numeric(12,2) default 0,  -- 进价
  sale_price numeric(12,2) default 0,      -- 售价
  stock numeric(14,2) default 0,           -- 当前库存（冗余字段，由触发器维护）
  stock_warn numeric(14,2) default 0,      -- 库存预警下限
  is_active boolean default true,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index if not exists idx_products_shop on products(shop_id);
create unique index if not exists uq_products_code on products(shop_id, code) where code is not null;

-- 4. 往来单位（供应商 / 客户共用，用 type 区分）
create table if not exists partners (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops(id) on delete cascade,
  type text not null default 'customer',  -- supplier / customer
  name text not null,
  contact text,
  phone text,
  address text,
  balance numeric(12,2) default 0,        -- 往来余额：正=客户欠我 / 供应商我欠他
  is_active boolean default true,
  created_at timestamptz default now()
);
create index if not exists idx_partners_shop on partners(shop_id, type);

-- 5. 单据主表：采购单 / 销售单 / 盘点单 统一
create table if not exists bills (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops(id) on delete cascade,
  bill_no text not null,                  -- 单号，如 XS20261208001
  type text not null,                     -- purchase / sale / stocktake / adjust
  partner_id uuid references partners(id),
  total_amount numeric(14,2) default 0,
  paid_amount numeric(14,2) default 0,
  status text not null default 'done',    -- draft / done / void
  remark text,
  created_by uuid references auth.users(id),
  bill_date date default current_date,
  created_at timestamptz default now()
);
create index if not exists idx_bills_shop on bills(shop_id, type, created_at desc);
-- 单号在账套内唯一，并发插入时由客户端捕获 23505 重试
create unique index if not exists uq_bills_no on bills(shop_id, bill_no);

-- 6. 单据明细
create table if not exists bill_items (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references bills(id) on delete cascade,
  product_id uuid not null references products(id),
  qty numeric(14,2) not null default 0,
  price numeric(12,2) not null default 0,
  amount numeric(14,2) not null default 0,
  created_at timestamptz default now()
);
create index if not exists idx_bill_items_bill on bill_items(bill_id);
create index if not exists idx_bill_items_product on bill_items(product_id);

-- 7. 库存流水（每次进出都记一条，可追溯）
create table if not exists stock_logs (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops(id) on delete cascade,
  product_id uuid not null references products(id),
  bill_id uuid references bills(id) on delete set null,
  change_qty numeric(14,2) not null,      -- 正=入库 负=出库
  stock_after numeric(14,2),
  note text,
  created_by uuid references auth.users(id),
  created_at timestamptz default now()
);
create index if not exists idx_stock_logs_shop on stock_logs(shop_id, created_at desc);

-- ============================================
-- 触发器：单据明细入库后自动更新商品库存 + 写流水
-- ============================================
create or replace function fn_apply_bill_item() returns trigger as $$
declare
  v_shop uuid;
  v_type text;
  v_delta numeric(14,2);
  v_new_stock numeric(14,2);
begin
  select b.shop_id, b.type into v_shop, v_type from bills b where b.id = NEW.bill_id;
  if v_shop is null then return NEW; end if;

  if v_type in ('purchase') then
    v_delta := NEW.qty;
  elsif v_type in ('sale') then
    v_delta := -NEW.qty;
  elsif v_type = 'stocktake' then
    v_delta := NEW.qty;  -- 盘点单里 qty 表示实际库存，见下方 before 调整
  else
    v_delta := NEW.qty;
  end if;

  update products set stock = coalesce(stock,0) + v_delta, updated_at = now()
    where id = NEW.product_id
    returning stock into v_new_stock;

  insert into stock_logs(shop_id, product_id, bill_id, change_qty, stock_after, created_by)
    values (v_shop, NEW.product_id, NEW.bill_id, v_delta, v_new_stock, auth.uid());

  return NEW;
end;
$$ language plpgsql security definer;

drop trigger if exists trg_bill_item on bill_items;
create trigger trg_bill_item after insert on bill_items
  for each row execute function fn_apply_bill_item();

-- 删除明细时回滚库存
create or replace function fn_revert_bill_item() returns trigger as $$
declare
  v_type text;
  v_delta numeric(14,2);
begin
  select type into v_type from bills where id = OLD.bill_id;
  if v_type = 'purchase' then v_delta := -OLD.qty;
  elsif v_type = 'sale' then v_delta := OLD.qty;
  else v_delta := -OLD.qty; end if;

  update products set stock = coalesce(stock,0) + v_delta where id = OLD.product_id;
  return OLD;
end;
$$ language plpgsql security definer;

drop trigger if exists trg_bill_item_del on bill_items;
create trigger trg_bill_item_del after delete on bill_items
  for each row execute function fn_revert_bill_item();
