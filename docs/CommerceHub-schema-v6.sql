-- CommerceHub schema v6 (based on CommerceHub-schema-v5.sql)
-- v6 changes (owner decision 2026-12-09: no Stripe Connect; every payment goes to one platform account):
--   1. stores: stripe_account_id, stripe_charges_enabled, stripe_payouts_enabled, stripe_details_submitted,
--      stripe_requirements, stripe_synced_at removed with stores_charges_require_account_check and
--      stores_stripe_account_id_unique. A store sells when it is active: stores_sellable_index filters on status only.
--   2. orders.stripe_destination_account_id removed (no destination charges).
--   3. payment_events: endpoint, payload_format and stripe_account_id removed (one webhook endpoint, snapshot
--      events only).
--   4. New vendor_payouts and vendor_ledger_entries: the vendor balance. A sale_credit (grand total minus platform
--      fee) is written when payment confirms an order and becomes available after the hold period; a refund_debit
--      reverses it; a payout_debit records money paid out by an admin. One entry per (order, type) and per payout.
--   5. New cart_merges: one row per merge id and user, so that a repeated guest cart merge isn't added twice.
--      Rows are pruned after 30 days.
--
-- v5 (based on CommerceHub-schema-v4.sql, generated from CommerceHub-ERD-v4.csv)
-- v5 changes (late-payment auto-refund fix, see spec-patch-v5-late-payment-refund.md):
--   1. orders_axes_consistency_check: an 'expired' order may carry refund_pending / refunded / refund_failed
--      (a payment that arrived after the order expired is refunded on the payment axis; status stays 'expired').
--   2. orders_status_transition_guard trigger: the DB rejects any orders.status change that is not in the
--      state machine (expired and cancelled are terminal; cancelled is reachable from pending_payment and confirmed).
--   3. order_status_history_status_transition_check: history rows on the status axis must be legal transitions.
--   orders_coupon_once_per_customer is UNCHANGED: because a late-paid order never leaves 'expired', it can no
--   longer re-enter the index and collide with a coupon the customer reused after expiry.
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE SEQUENCE order_number_seq AS bigint START WITH 1 INCREMENT BY 1;

CREATE TABLE users (
    id bigserial NOT NULL PRIMARY KEY,
    name varchar(120) NOT NULL,
    email varchar(255) NOT NULL UNIQUE CHECK (email = lower(email)),
    email_verified_at timestamptz,
    password varchar(255) NOT NULL,
    is_platform_admin boolean NOT NULL DEFAULT false,
    is_demo boolean NOT NULL DEFAULT false,
    demo_role varchar(20) CHECK (demo_role IN ('customer', 'vendor', 'admin')),
    is_sandbox boolean NOT NULL DEFAULT false,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE stores (
    id bigserial NOT NULL PRIMARY KEY,
    owner_id bigint NOT NULL UNIQUE,
    name varchar(120) NOT NULL,
    slug varchar(80) NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    description text,
    logo_object_key varchar(255) CHECK (logo_object_key ~ '^stores/[0-9]+/[0-9a-f-]{36}$'),
    theme jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(theme) = 'object' AND (NOT theme ? 'primary_color' OR theme->>'primary_color' ~ '^#[0-9A-Fa-f]{6}$')),
    status varchar(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'active', 'suspended', 'rejected')),
    rejection_reason text,
    submitted_at timestamptz NOT NULL DEFAULT now(),
    reviewed_at timestamptz,
    reviewed_by bigint,
    is_demo boolean NOT NULL DEFAULT false,
    is_sandbox boolean NOT NULL DEFAULT false,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE store_pages (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL UNIQUE,
    draft_sections jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(draft_sections) = 'array'),
    published_sections jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(published_sections) = 'array'),
    schema_version smallint NOT NULL DEFAULT 1 CHECK (schema_version >= 1),
    published_at timestamptz,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE categories (
    id bigserial NOT NULL PRIMARY KEY,
    parent_id bigint,
    name varchar(100) NOT NULL,
    name_ar varchar(100) NOT NULL,
    slug varchar(120) NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    level smallint GENERATED ALWAYS AS (CASE WHEN parent_id IS NULL THEN 1 ELSE 2 END) STORED NOT NULL,
    parent_level smallint GENERATED ALWAYS AS (CASE WHEN parent_id IS NULL THEN NULL ELSE 1 END) STORED,
    sort_order integer NOT NULL DEFAULT 0,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE products (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    category_id bigint NOT NULL,
    name varchar(200) NOT NULL,
    slug varchar(220) NOT NULL CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    description text,
    status varchar(20) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'active', 'archived')),
    featured_status varchar(20) NOT NULL DEFAULT 'none' CHECK (featured_status IN ('none', 'nominated', 'approved', 'rejected')),
    featured_nominated_at timestamptz,
    featured_at timestamptz,
    featured_reviewed_by bigint,
    archived_at timestamptz,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE product_images (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    product_id bigint NOT NULL,
    variant_id bigint,
    object_key varchar(255) NOT NULL UNIQUE,
    alt_text varchar(255),
    width integer NOT NULL CHECK (width > 0),
    height integer NOT NULL CHECK (height > 0),
    sort_order smallint NOT NULL DEFAULT 0,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE product_variants (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    product_id bigint NOT NULL,
    sku varchar(64) NOT NULL,
    attributes jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(attributes) = 'object'),
    options_signature varchar(255) NOT NULL DEFAULT '',
    price_cents bigint NOT NULL CHECK (price_cents >= 0),
    compare_at_price_cents bigint,
    on_hand integer NOT NULL DEFAULT 0 CHECK (on_hand >= 0),
    reserved integer NOT NULL DEFAULT 0,
    status varchar(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'archived')),
    position smallint NOT NULL DEFAULT 0,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE inventory_movements (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    variant_id bigint NOT NULL,
    order_id bigint,
    type varchar(20) NOT NULL CHECK (type IN ('adjustment', 'reserve', 'release', 'commit', 'restock')),
    on_hand_delta integer NOT NULL,
    reserved_delta integer NOT NULL,
    on_hand_after integer NOT NULL CHECK (on_hand_after >= 0),
    reserved_after integer NOT NULL CHECK (reserved_after >= 0),
    actor_type varchar(20) NOT NULL CHECK (actor_type IN ('customer', 'vendor', 'admin', 'system', 'stripe')),
    actor_id bigint,
    note varchar(255),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE cart_items (
    id bigserial NOT NULL PRIMARY KEY,
    user_id bigint NOT NULL,
    store_id bigint NOT NULL,
    variant_id bigint NOT NULL,
    quantity smallint NOT NULL CHECK (quantity BETWEEN 1 AND 10),
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE cart_merges (
    id bigserial NOT NULL PRIMARY KEY,
    user_id bigint NOT NULL,
    merge_id uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE coupons (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    code varchar(40) NOT NULL CHECK (code = upper(code) AND code ~ '^[A-Z0-9_-]{3,40}$'),
    type varchar(20) NOT NULL CHECK (type IN ('fixed', 'percentage')),
    amount_cents bigint,
    percent_bps integer,
    min_subtotal_cents bigint CHECK (min_subtotal_cents >= 0),
    starts_at timestamptz,
    expires_at timestamptz,
    usage_limit integer CHECK (usage_limit > 0),
    used_count integer NOT NULL DEFAULT 0 CHECK (used_count >= 0),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE orders (
    id bigserial NOT NULL PRIMARY KEY,
    number varchar(20) NOT NULL DEFAULT 'CH-' || to_char(nextval('order_number_seq'), 'FM9999999999000000') UNIQUE,
    user_id bigint NOT NULL,
    store_id bigint NOT NULL,
    status varchar(20) NOT NULL DEFAULT 'pending_payment' CHECK (status IN ('pending_payment', 'confirmed', 'expired', 'cancelled')),
    payment_status varchar(20) NOT NULL DEFAULT 'unpaid' CHECK (payment_status IN ('unpaid', 'paid', 'failed', 'refund_pending', 'refunded', 'refund_failed')),
    fulfillment_status varchar(20) NOT NULL DEFAULT 'unfulfilled' CHECK (fulfillment_status IN ('unfulfilled', 'processing', 'shipped', 'delivered')),
    currency char(3) NOT NULL DEFAULT 'USD' CHECK (currency = 'USD'),
    subtotal_cents bigint NOT NULL CHECK (subtotal_cents >= 0),
    discount_cents bigint NOT NULL DEFAULT 0 CHECK (discount_cents >= 0),
    shipping_cents bigint NOT NULL CHECK (shipping_cents >= 0),
    tax_cents bigint NOT NULL CHECK (tax_cents >= 0),
    grand_total_cents bigint NOT NULL CHECK (grand_total_cents > 0),
    platform_fee_cents bigint NOT NULL CHECK (platform_fee_cents >= 0),
    tax_rate_bps integer NOT NULL CHECK (tax_rate_bps BETWEEN 0 AND 10000),
    platform_fee_bps integer NOT NULL CHECK (platform_fee_bps BETWEEN 0 AND 10000),
    coupon_id bigint,
    coupon_code varchar(40),
    shipping_address jsonb NOT NULL CHECK (jsonb_typeof(shipping_address) = 'object' AND shipping_address ?& array['recipient_name', 'line1', 'city', 'postal_code', 'country']),
    cart_hash char(64) CHECK (cart_hash ~ '^[0-9a-f]{64}$'),
    reserved_until timestamptz,
    stripe_checkout_session_id varchar(255) UNIQUE,
    checkout_url text,
    stripe_payment_intent_id varchar(255) UNIQUE,
    stripe_charge_id varchar(255),
    stripe_refund_id varchar(255) UNIQUE,
    refund_failure_reason text,
    paid_at timestamptz,
    expired_at timestamptz,
    cancelled_at timestamptz,
    refund_requested_at timestamptz,
    refunded_at timestamptz,
    shipped_at timestamptz,
    delivered_at timestamptz,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE order_items (
    id bigserial NOT NULL PRIMARY KEY,
    order_id bigint NOT NULL,
    store_id bigint NOT NULL,
    variant_id bigint NOT NULL,
    product_name varchar(200) NOT NULL,
    variant_label varchar(255) NOT NULL DEFAULT '',
    sku varchar(64) NOT NULL,
    unit_price_cents bigint NOT NULL CHECK (unit_price_cents >= 0),
    quantity smallint NOT NULL CHECK (quantity BETWEEN 1 AND 10),
    line_total_cents bigint NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE order_status_history (
    id bigserial NOT NULL PRIMARY KEY,
    order_id bigint NOT NULL,
    axis varchar(20) NOT NULL CHECK (axis IN ('status', 'payment_status', 'fulfillment_status')),
    from_value varchar(30),
    to_value varchar(30) NOT NULL,
    actor_type varchar(20) NOT NULL CHECK (actor_type IN ('customer', 'vendor', 'admin', 'system', 'stripe')),
    actor_id bigint,
    reason varchar(40) CHECK (reason IN ('SESSION_EXPIRED', 'ASYNC_PAYMENT_FAILED', 'CUSTOMER_ABANDONED', 'STORE_SUSPENDED', 'CUSTOMER_CANCELLED', 'VENDOR_CANCELLED', 'ADMIN_CANCELLED', 'AMOUNT_MISMATCH', 'ORDER_NOT_PAYABLE')),
    payment_event_id bigint,
    metadata jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE payment_events (
    id bigserial NOT NULL PRIMARY KEY,
    stripe_event_id varchar(255) NOT NULL UNIQUE,
    type varchar(100) NOT NULL,
    api_version varchar(40),
    livemode boolean NOT NULL DEFAULT false CHECK (livemode = false),
    object_type varchar(60),
    object_id varchar(255),
    order_id bigint,
    store_id bigint,
    payload jsonb NOT NULL,
    stripe_created_at timestamptz NOT NULL,
    received_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz,
    outcome varchar(20) CHECK (outcome IN ('processed', 'ignored', 'failed')),
    attempts smallint NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    error text
);

CREATE TABLE vendor_payouts (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    amount_cents bigint NOT NULL CHECK (amount_cents > 0),
    reference varchar(100),
    note text,
    paid_by bigint,
    paid_at timestamptz NOT NULL DEFAULT now(),
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE vendor_ledger_entries (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    type varchar(20) NOT NULL CHECK (type IN ('sale_credit', 'refund_debit', 'payout_debit')),
    amount_cents bigint NOT NULL,
    order_id bigint,
    payout_id bigint,
    available_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE store_status_history (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    from_status varchar(20) CHECK (from_status IN ('pending', 'active', 'suspended', 'rejected')),
    to_status varchar(20) NOT NULL CHECK (to_status IN ('pending', 'active', 'suspended', 'rejected')),
    actor_type varchar(20) NOT NULL CHECK (actor_type IN ('vendor', 'admin', 'system')),
    actor_id bigint,
    reason text,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE admin_alerts (
    id bigserial NOT NULL PRIMARY KEY,
    type varchar(40) NOT NULL CHECK (type IN ('refund_failed', 'auto_refund_amount_mismatch', 'auto_refund_order_not_payable', 'webhook_processing_failed')),
    order_id bigint,
    store_id bigint,
    payment_event_id bigint,
    message varchar(500) NOT NULL,
    context jsonb,
    resolved_at timestamptz,
    resolved_by bigint,
    resolution_note text,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE store_newsletter_subscribers (
    id bigserial NOT NULL PRIMARY KEY,
    store_id bigint NOT NULL,
    email varchar(255) NOT NULL CHECK (email = lower(email)),
    user_id bigint,
    subscribed_at timestamptz NOT NULL DEFAULT now(),
    unsubscribed_at timestamptz,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE user_addresses (
    id bigserial NOT NULL PRIMARY KEY,
    user_id bigint NOT NULL,
    label varchar(50),
    recipient_name varchar(120) NOT NULL,
    phone varchar(30),
    line1 varchar(255) NOT NULL,
    line2 varchar(255),
    city varchar(120) NOT NULL,
    state varchar(120),
    postal_code varchar(20) NOT NULL,
    country char(2) NOT NULL CHECK (country ~ '^[A-Z]{2}$'),
    is_default boolean NOT NULL DEFAULT false,
    created_at timestamptz,
    updated_at timestamptz
);

CREATE TABLE sandbox_sessions (
    id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id bigint NOT NULL UNIQUE,
    store_id bigint NOT NULL UNIQUE,
    template_store_id bigint NOT NULL,
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE personal_access_tokens (
    id bigserial NOT NULL PRIMARY KEY,
    tokenable_type varchar(255) NOT NULL,
    tokenable_id bigint NOT NULL,
    name text NOT NULL,
    token varchar(64) NOT NULL UNIQUE,
    abilities text,
    last_used_at timestamp(0),
    expires_at timestamp(0),
    created_at timestamp(0),
    updated_at timestamp(0)
);

CREATE TABLE password_reset_tokens (
    email varchar(255) NOT NULL PRIMARY KEY,
    token varchar(255) NOT NULL,
    created_at timestamp(0)
);

CREATE TABLE jobs (
    id bigserial NOT NULL PRIMARY KEY,
    queue varchar(255) NOT NULL,
    payload text NOT NULL,
    attempts smallint NOT NULL,
    reserved_at integer,
    available_at integer NOT NULL,
    created_at integer NOT NULL
);

CREATE TABLE failed_jobs (
    id bigserial NOT NULL PRIMARY KEY,
    uuid varchar(255) NOT NULL UNIQUE,
    connection text NOT NULL,
    queue text NOT NULL,
    payload text NOT NULL,
    exception text NOT NULL,
    failed_at timestamp(0) NOT NULL DEFAULT CURRENT_TIMESTAMP
);

ALTER TABLE users ADD CONSTRAINT users_demo_role_flag_check CHECK (is_demo OR demo_role IS NULL);
ALTER TABLE stores ADD CONSTRAINT stores_rejection_reason_check CHECK (status <> 'rejected' OR rejection_reason IS NOT NULL);
ALTER TABLE stores ADD CONSTRAINT stores_reviewed_check CHECK (status = 'pending' OR reviewed_at IS NOT NULL);
ALTER TABLE categories ADD CONSTRAINT categories_id_level_unique UNIQUE (id, level);
ALTER TABLE categories ADD CONSTRAINT categories_parent_name_unique UNIQUE NULLS NOT DISTINCT (parent_id, name);
ALTER TABLE categories ADD CONSTRAINT categories_parent_name_ar_unique UNIQUE NULLS NOT DISTINCT (parent_id, name_ar);
ALTER TABLE categories ADD CONSTRAINT categories_not_self_parent_check CHECK (parent_id IS NULL OR parent_id <> id);
ALTER TABLE products ADD CONSTRAINT products_store_id_id_unique UNIQUE (store_id, id);
ALTER TABLE products ADD CONSTRAINT products_store_id_slug_unique UNIQUE (store_id, slug);
ALTER TABLE products ADD CONSTRAINT products_featured_at_check CHECK (featured_status <> 'approved' OR featured_at IS NOT NULL);
ALTER TABLE products ADD CONSTRAINT products_archived_at_check CHECK ((status = 'archived') = (archived_at IS NOT NULL));
ALTER TABLE product_images ADD CONSTRAINT product_images_object_key_check CHECK (object_key ~ '^products/[0-9]+/[0-9a-f-]{36}$' AND split_part(object_key, '/', 2) = store_id::text);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_store_id_id_unique UNIQUE (store_id, id);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_product_id_id_unique UNIQUE (product_id, id);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_product_signature_unique UNIQUE (product_id, options_signature);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_store_sku_unique UNIQUE (store_id, sku);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_reserved_check CHECK (reserved >= 0 AND reserved <= on_hand);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_compare_at_check CHECK (compare_at_price_cents IS NULL OR compare_at_price_cents > price_cents);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_simple_signature_check CHECK ((options_signature = '') = (attributes = '{}'::jsonb));
ALTER TABLE inventory_movements ADD CONSTRAINT inventory_movements_delta_check CHECK ((type = 'reserve' AND on_hand_delta = 0 AND reserved_delta > 0) OR (type = 'release' AND on_hand_delta = 0 AND reserved_delta < 0) OR (type = 'commit' AND on_hand_delta < 0 AND reserved_delta = on_hand_delta) OR (type = 'restock' AND on_hand_delta > 0 AND reserved_delta = 0) OR (type = 'adjustment' AND on_hand_delta <> 0 AND reserved_delta = 0));
ALTER TABLE inventory_movements ADD CONSTRAINT inventory_movements_order_check CHECK ((type = 'adjustment') = (order_id IS NULL));
ALTER TABLE inventory_movements ADD CONSTRAINT inventory_movements_after_check CHECK (reserved_after <= on_hand_after);
ALTER TABLE cart_items ADD CONSTRAINT cart_items_user_variant_unique UNIQUE (user_id, variant_id);
ALTER TABLE cart_merges ADD CONSTRAINT cart_merges_user_merge_unique UNIQUE (user_id, merge_id);
ALTER TABLE coupons ADD CONSTRAINT coupons_store_code_unique UNIQUE (store_id, code);
ALTER TABLE coupons ADD CONSTRAINT coupons_store_id_id_unique UNIQUE (store_id, id);
ALTER TABLE coupons ADD CONSTRAINT coupons_type_value_check CHECK ((type = 'fixed' AND amount_cents > 0 AND percent_bps IS NULL) OR (type = 'percentage' AND percent_bps BETWEEN 1 AND 10000 AND amount_cents IS NULL));
ALTER TABLE coupons ADD CONSTRAINT coupons_window_check CHECK (starts_at IS NULL OR expires_at IS NULL OR expires_at > starts_at);
ALTER TABLE coupons ADD CONSTRAINT coupons_usage_check CHECK (usage_limit IS NULL OR used_count <= usage_limit);
ALTER TABLE orders ADD CONSTRAINT orders_store_id_id_unique UNIQUE (store_id, id);
ALTER TABLE orders ADD CONSTRAINT orders_total_equation_check CHECK (grand_total_cents = subtotal_cents - discount_cents + shipping_cents + tax_cents);
ALTER TABLE orders ADD CONSTRAINT orders_discount_check CHECK (discount_cents <= subtotal_cents);
ALTER TABLE orders ADD CONSTRAINT orders_platform_fee_check CHECK (platform_fee_cents <= subtotal_cents - discount_cents);
ALTER TABLE orders ADD CONSTRAINT orders_coupon_snapshot_check CHECK ((coupon_id IS NULL) = (coupon_code IS NULL));
ALTER TABLE orders ADD CONSTRAINT orders_axes_consistency_check CHECK ((status = 'pending_payment' AND payment_status = 'unpaid') OR (status = 'expired' AND payment_status IN ('unpaid', 'failed', 'refund_pending', 'refunded', 'refund_failed')) OR (status = 'confirmed' AND payment_status = 'paid') OR (status = 'cancelled' AND payment_status IN ('refund_pending', 'refunded', 'refund_failed')));
ALTER TABLE orders ADD CONSTRAINT orders_fulfillment_check CHECK (fulfillment_status = 'unfulfilled' OR status = 'confirmed');
ALTER TABLE orders ADD CONSTRAINT orders_pending_reservation_check CHECK (status <> 'pending_payment' OR reserved_until IS NOT NULL);
ALTER TABLE orders ADD CONSTRAINT orders_paid_at_check CHECK (payment_status NOT IN ('paid', 'refund_pending', 'refunded', 'refund_failed') OR paid_at IS NOT NULL);
ALTER TABLE orders ADD CONSTRAINT orders_refunded_at_check CHECK (payment_status <> 'refunded' OR refunded_at IS NOT NULL);
ALTER TABLE order_items ADD CONSTRAINT order_items_line_total_check CHECK (line_total_cents = unit_price_cents * quantity);
ALTER TABLE order_items ADD CONSTRAINT order_items_order_variant_unique UNIQUE (order_id, variant_id);
ALTER TABLE order_status_history ADD CONSTRAINT order_status_history_values_check CHECK ((axis = 'status' AND to_value IN ('pending_payment', 'confirmed', 'expired', 'cancelled') AND (from_value IS NULL OR from_value IN ('pending_payment', 'confirmed', 'expired', 'cancelled'))) OR (axis = 'payment_status' AND to_value IN ('unpaid', 'paid', 'failed', 'refund_pending', 'refunded', 'refund_failed') AND (from_value IS NULL OR from_value IN ('unpaid', 'paid', 'failed', 'refund_pending', 'refunded', 'refund_failed'))) OR (axis = 'fulfillment_status' AND to_value IN ('unfulfilled', 'processing', 'shipped', 'delivered') AND (from_value IS NULL OR from_value IN ('unfulfilled', 'processing', 'shipped', 'delivered'))));
ALTER TABLE order_status_history ADD CONSTRAINT order_status_history_status_transition_check CHECK (axis <> 'status' OR (from_value IS NULL AND to_value = 'pending_payment') OR (from_value = 'pending_payment' AND to_value IN ('confirmed', 'expired', 'cancelled')) OR (from_value = 'confirmed' AND to_value = 'cancelled'));
ALTER TABLE order_status_history ADD CONSTRAINT order_status_history_actor_check CHECK (actor_type NOT IN ('system', 'stripe') OR actor_id IS NULL);
ALTER TABLE payment_events ADD CONSTRAINT payment_events_outcome_processed_check CHECK (outcome NOT IN ('processed', 'ignored') OR processed_at IS NOT NULL);
ALTER TABLE store_status_history ADD CONSTRAINT store_status_history_transition_check CHECK ((from_status IS NULL AND to_status = 'pending') OR (from_status = 'pending' AND to_status IN ('active', 'rejected')) OR (from_status = 'rejected' AND to_status = 'pending') OR (from_status = 'active' AND to_status = 'suspended') OR (from_status = 'suspended' AND to_status = 'active'));
ALTER TABLE admin_alerts ADD CONSTRAINT admin_alerts_order_required_check CHECK (type = 'webhook_processing_failed' OR order_id IS NOT NULL);
ALTER TABLE store_newsletter_subscribers ADD CONSTRAINT store_newsletter_subscribers_store_email_unique UNIQUE (store_id, email);
ALTER TABLE sandbox_sessions ADD CONSTRAINT sandbox_sessions_template_check CHECK (store_id <> template_store_id);
ALTER TABLE vendor_payouts ADD CONSTRAINT vendor_payouts_store_id_id_unique UNIQUE (store_id, id);
ALTER TABLE vendor_ledger_entries ADD CONSTRAINT vendor_ledger_entries_sign_check CHECK ((type = 'sale_credit' AND amount_cents > 0) OR (type IN ('refund_debit', 'payout_debit') AND amount_cents < 0));
ALTER TABLE vendor_ledger_entries ADD CONSTRAINT vendor_ledger_entries_reference_check CHECK ((type IN ('sale_credit', 'refund_debit') AND order_id IS NOT NULL AND payout_id IS NULL) OR (type = 'payout_debit' AND payout_id IS NOT NULL AND order_id IS NULL));

ALTER TABLE stores ADD CONSTRAINT stores_owner_id_foreign FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT;
ALTER TABLE stores ADD CONSTRAINT stores_reviewed_by_foreign FOREIGN KEY (reviewed_by) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE store_pages ADD CONSTRAINT store_pages_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE categories ADD CONSTRAINT categories_parent_level_foreign FOREIGN KEY (parent_id, parent_level) REFERENCES categories (id, level) ON DELETE RESTRICT;
ALTER TABLE products ADD CONSTRAINT products_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE products ADD CONSTRAINT products_category_id_foreign FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE RESTRICT;
ALTER TABLE products ADD CONSTRAINT products_featured_reviewed_by_foreign FOREIGN KEY (featured_reviewed_by) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE product_images ADD CONSTRAINT product_images_product_foreign FOREIGN KEY (store_id, product_id) REFERENCES products (store_id, id) ON DELETE CASCADE;
ALTER TABLE product_images ADD CONSTRAINT product_images_variant_foreign FOREIGN KEY (product_id, variant_id) REFERENCES product_variants (product_id, id) ON DELETE SET NULL (variant_id);
ALTER TABLE product_variants ADD CONSTRAINT product_variants_product_foreign FOREIGN KEY (store_id, product_id) REFERENCES products (store_id, id) ON DELETE CASCADE;
ALTER TABLE inventory_movements ADD CONSTRAINT inventory_movements_actor_id_foreign FOREIGN KEY (actor_id) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE inventory_movements ADD CONSTRAINT inventory_movements_variant_foreign FOREIGN KEY (store_id, variant_id) REFERENCES product_variants (store_id, id) ON DELETE CASCADE;
ALTER TABLE inventory_movements ADD CONSTRAINT inventory_movements_order_foreign FOREIGN KEY (store_id, order_id) REFERENCES orders (store_id, id) ON DELETE CASCADE;
ALTER TABLE cart_items ADD CONSTRAINT cart_items_user_id_foreign FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE cart_items ADD CONSTRAINT cart_items_variant_foreign FOREIGN KEY (store_id, variant_id) REFERENCES product_variants (store_id, id) ON DELETE CASCADE;
ALTER TABLE cart_merges ADD CONSTRAINT cart_merges_user_id_foreign FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE coupons ADD CONSTRAINT coupons_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE orders ADD CONSTRAINT orders_user_id_foreign FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE RESTRICT;
ALTER TABLE orders ADD CONSTRAINT orders_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE RESTRICT;
ALTER TABLE orders ADD CONSTRAINT orders_coupon_foreign FOREIGN KEY (store_id, coupon_id) REFERENCES coupons (store_id, id) ON DELETE RESTRICT;
ALTER TABLE order_items ADD CONSTRAINT order_items_order_foreign FOREIGN KEY (store_id, order_id) REFERENCES orders (store_id, id) ON DELETE CASCADE;
ALTER TABLE order_items ADD CONSTRAINT order_items_variant_foreign FOREIGN KEY (store_id, variant_id) REFERENCES product_variants (store_id, id) ON DELETE RESTRICT;
ALTER TABLE order_status_history ADD CONSTRAINT order_status_history_order_id_foreign FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
ALTER TABLE order_status_history ADD CONSTRAINT order_status_history_actor_id_foreign FOREIGN KEY (actor_id) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE order_status_history ADD CONSTRAINT order_status_history_payment_event_id_foreign FOREIGN KEY (payment_event_id) REFERENCES payment_events(id) ON DELETE SET NULL;
ALTER TABLE payment_events ADD CONSTRAINT payment_events_order_id_foreign FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL;
ALTER TABLE payment_events ADD CONSTRAINT payment_events_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE SET NULL;
ALTER TABLE store_status_history ADD CONSTRAINT store_status_history_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE store_status_history ADD CONSTRAINT store_status_history_actor_id_foreign FOREIGN KEY (actor_id) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE admin_alerts ADD CONSTRAINT admin_alerts_order_id_foreign FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
ALTER TABLE admin_alerts ADD CONSTRAINT admin_alerts_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE admin_alerts ADD CONSTRAINT admin_alerts_payment_event_id_foreign FOREIGN KEY (payment_event_id) REFERENCES payment_events(id) ON DELETE SET NULL;
ALTER TABLE admin_alerts ADD CONSTRAINT admin_alerts_resolved_by_foreign FOREIGN KEY (resolved_by) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE store_newsletter_subscribers ADD CONSTRAINT store_newsletter_subscribers_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE store_newsletter_subscribers ADD CONSTRAINT store_newsletter_subscribers_user_id_foreign FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE user_addresses ADD CONSTRAINT user_addresses_user_id_foreign FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE sandbox_sessions ADD CONSTRAINT sandbox_sessions_user_id_foreign FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE sandbox_sessions ADD CONSTRAINT sandbox_sessions_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE CASCADE;
ALTER TABLE sandbox_sessions ADD CONSTRAINT sandbox_sessions_template_store_id_foreign FOREIGN KEY (template_store_id) REFERENCES stores(id) ON DELETE RESTRICT;
ALTER TABLE vendor_payouts ADD CONSTRAINT vendor_payouts_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE RESTRICT;
ALTER TABLE vendor_payouts ADD CONSTRAINT vendor_payouts_paid_by_foreign FOREIGN KEY (paid_by) REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE vendor_ledger_entries ADD CONSTRAINT vendor_ledger_entries_store_id_foreign FOREIGN KEY (store_id) REFERENCES stores(id) ON DELETE RESTRICT;
ALTER TABLE vendor_ledger_entries ADD CONSTRAINT vendor_ledger_entries_order_foreign FOREIGN KEY (store_id, order_id) REFERENCES orders (store_id, id) ON DELETE RESTRICT;
ALTER TABLE vendor_ledger_entries ADD CONSTRAINT vendor_ledger_entries_payout_foreign FOREIGN KEY (store_id, payout_id) REFERENCES vendor_payouts (store_id, id) ON DELETE RESTRICT;

CREATE UNIQUE INDEX users_demo_role_unique ON users (demo_role) WHERE demo_role IS NOT NULL;
CREATE INDEX stores_review_queue_index ON stores (status, submitted_at);
CREATE INDEX stores_sellable_index ON stores (name) WHERE status = 'active';
CREATE INDEX categories_parent_sort_index ON categories (parent_id, sort_order);
CREATE INDEX products_name_trgm_index ON products USING gin (name gin_trgm_ops);
CREATE INDEX products_featured_index ON products (featured_at DESC) WHERE featured_status = 'approved';
CREATE INDEX products_featured_queue_index ON products (featured_nominated_at) WHERE featured_status = 'nominated';
CREATE INDEX products_store_status_index ON products (store_id, status);
CREATE INDEX products_category_index ON products (category_id);
CREATE INDEX product_images_product_sort_index ON product_images (product_id, sort_order);
CREATE INDEX product_variants_product_position_index ON product_variants (product_id, position);
CREATE UNIQUE INDEX inventory_movements_exactly_once ON inventory_movements (order_id, variant_id, type) WHERE order_id IS NOT NULL;
CREATE INDEX inventory_movements_variant_created_index ON inventory_movements (variant_id, created_at DESC);
CREATE INDEX inventory_movements_store_created_index ON inventory_movements (store_id, created_at DESC);
CREATE INDEX cart_items_user_store_index ON cart_items (user_id, store_id);
CREATE UNIQUE INDEX orders_one_pending_per_store ON orders (user_id, store_id) WHERE status = 'pending_payment';
CREATE UNIQUE INDEX orders_coupon_once_per_customer ON orders (coupon_id, user_id) WHERE coupon_id IS NOT NULL AND status <> 'expired';
CREATE INDEX orders_store_created_index ON orders (store_id, created_at DESC);
CREATE INDEX orders_store_filter_index ON orders (store_id, status, fulfillment_status);
CREATE INDEX orders_user_created_index ON orders (user_id, created_at DESC);
CREATE INDEX orders_pending_expiry_index ON orders (reserved_until) WHERE status = 'pending_payment';
CREATE INDEX order_items_variant_index ON order_items (variant_id);
CREATE INDEX order_status_history_order_created_index ON order_status_history (order_id, created_at);
CREATE INDEX payment_events_type_received_index ON payment_events (type, received_at);
CREATE INDEX payment_events_object_index ON payment_events (object_id);
CREATE INDEX payment_events_order_index ON payment_events (order_id);
CREATE INDEX payment_events_unprocessed_index ON payment_events (received_at) WHERE processed_at IS NULL;
CREATE INDEX store_status_history_store_created_index ON store_status_history (store_id, created_at);
CREATE UNIQUE INDEX admin_alerts_open_unique ON admin_alerts (type, order_id) WHERE resolved_at IS NULL AND order_id IS NOT NULL;
CREATE INDEX admin_alerts_open_index ON admin_alerts (created_at DESC) WHERE resolved_at IS NULL;
CREATE UNIQUE INDEX user_addresses_one_default ON user_addresses (user_id) WHERE is_default;
CREATE INDEX sandbox_sessions_expires_index ON sandbox_sessions (expires_at);
CREATE INDEX personal_access_tokens_tokenable_type_tokenable_id_index ON personal_access_tokens (tokenable_type, tokenable_id);
CREATE INDEX personal_access_tokens_expires_at_index ON personal_access_tokens (expires_at);
CREATE INDEX jobs_queue_index ON jobs (queue);
CREATE UNIQUE INDEX vendor_ledger_entries_order_once ON vendor_ledger_entries (order_id, type) WHERE order_id IS NOT NULL;
CREATE UNIQUE INDEX vendor_ledger_entries_payout_once ON vendor_ledger_entries (payout_id) WHERE payout_id IS NOT NULL;
CREATE INDEX vendor_ledger_entries_store_available_index ON vendor_ledger_entries (store_id, available_at);
CREATE INDEX vendor_payouts_store_paid_index ON vendor_payouts (store_id, paid_at);

-- v5: status-axis state machine enforced in the database (defence in depth for OrderStatus::canTransitionTo()).
CREATE FUNCTION orders_guard_status_transition() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
        (OLD.status = 'pending_payment' AND NEW.status IN ('confirmed', 'expired', 'cancelled'))
        OR (OLD.status = 'confirmed' AND NEW.status = 'cancelled')
    ) THEN
        RAISE EXCEPTION 'illegal order status transition % -> % (order %)', OLD.status, NEW.status, OLD.id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'orders_status_transition_guard';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER orders_status_transition_guard
    BEFORE UPDATE OF status ON orders
    FOR EACH ROW EXECUTE FUNCTION orders_guard_status_transition();
