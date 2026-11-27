-- AAYUWORK schema. Run once: Supabase > SQL Editor > New query > Run.
create extension if not exists pgcrypto;

create table if not exists categories (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  name text not null
);

create table if not exists products (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  name text not null,
  description text,
  category_id uuid references categories(id) on delete set null,
  price_paise integer not null check (price_paise >= 0),   -- money in paise (100 paise = Rs 1)
  stock integer not null default 0 check (stock >= 0),
  images text[] not null default '{}',
  variants text[] not null default '{}',
  personalisable boolean not null default false,
  is_demo boolean not null default true,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create table if not exists orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete set null,
  email text not null,
  name text not null,
  phone text not null,
  address jsonb not null,
  subtotal_paise integer not null,
  status text not null default 'pending_payment'
    check (status in ('pending_payment','paid','packed','shipped','delivered','cancelled')),
  razorpay_order_id text unique,
  razorpay_payment_id text,
  created_at timestamptz not null default now()
);

create table if not exists order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders(id) on delete cascade,
  product_id uuid references products(id) on delete set null,
  product_name text not null,
  variant text,
  personalisation text,
  unit_price_paise integer not null,
  quantity integer not null check (quantity > 0)
);

alter table categories enable row level security;
alter table products enable row level security;
alter table admins enable row level security;
alter table orders enable row level security;
alter table order_items enable row level security;

-- Admin check. Security definer avoids recursion through the admins table.
create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid());
$$;

-- Public: read categories and active products.
create policy "read categories" on categories for select using (true);
create policy "read active products" on products for select using (is_active or is_admin());

-- Admins: manage catalogue and orders.
create policy "admin manage categories" on categories for all using (is_admin()) with check (is_admin());
create policy "admin manage products" on products for all using (is_admin()) with check (is_admin());
create policy "admin read orders" on orders for select using (is_admin());
create policy "admin update orders" on orders for update using (is_admin()) with check (is_admin());
create policy "admin read order items" on order_items for select using (is_admin());

-- Customers: read only their own orders (when logged in).
create policy "customer read own orders" on orders for select using (auth.uid() = user_id);
create policy "customer read own order items" on order_items for select
  using (exists (select 1 from orders o where o.id = order_id and o.user_id = auth.uid()));

-- No anonymous insert/update on orders. Orders are written only by server routes
-- using the service role key.

-- Stock reduction after verified payment. Callable by the server only.
create or replace function decrement_stock(p_id uuid, p_qty integer) returns void
language sql security definer set search_path = public as $$
  update products set stock = stock - p_qty where id = p_id and stock >= p_qty;
$$;
revoke execute on function decrement_stock(uuid, integer) from public, anon, authenticated;

-- Demo seed data. Placeholders only: replace or delete before launch.
insert into categories (slug, name) values
  ('name-keychains', 'Name keychains'),
  ('charms', 'Charms')
on conflict (slug) do nothing;

insert into products (slug, name, description, category_id, price_paise, stock, variants, personalisable, is_demo)
select 'demo-name-tag', 'DEMO – Brass name tag', 'Placeholder product. Replace with your real listing.', id, 49900, 25, array['Black','Cream'], true, true
from categories where slug = 'name-keychains'
on conflict (slug) do nothing;

insert into products (slug, name, description, category_id, price_paise, stock, variants, personalisable, is_demo)
select 'demo-leather-tassel', 'DEMO – Leather tassel', 'Placeholder product. Replace with your real listing.', id, 69900, 10, array['Tan','Black'], false, true
from categories where slug = 'name-keychains'
on conflict (slug) do nothing;

insert into products (slug, name, description, category_id, price_paise, stock, variants, personalisable, is_demo)
select 'demo-charm', 'DEMO – Charm', 'Placeholder product. Replace with your real listing.', id, 39900, 40, array[]::text[], false, true
from categories where slug = 'charms'
on conflict (slug) do nothing;
