"""Generate internally consistent OMS orders, line items and status/return events."""
import random
from datetime import timedelta
from generators.common import *


def run(target_gb=20):
    master_oms()
    db = "ecommerce_oms_db"
    count = int(cfg.OMS_ORDER_COUNT) if cfg.OMS_ORDER_COUNT is not None else max(1000, int(target_gb * 25000))
    start = max_id(db, "orders", "order_id") + 1

    conn = connect(db)
    cur = conn.cursor()
    cur.execute("""
        SELECT listing_id, seller_id, product_id, marketplace_id,
               selling_price, seller_cost_price
        FROM dbo.seller_listings
        WHERE listing_status='ACTIVE'
        ORDER BY listing_id
    """)
    listings = cur.fetchall()
    conn.close()
    if not listings:
        raise RuntimeError("No active seller listings found; OMS master data was not created.")
    listings_by_marketplace = {}
    for listing in listings:
        listings_by_marketplace.setdefault(int(listing[3]), []).append(listing)

    customers = MASTER_CUSTOMERS
    order_rows, item_rows, history_rows, return_rows = [], [], [], []
    next_item = max_id(db, "order_items", "order_item_id") + 1
    next_history = max_id(db, "order_status_history", "history_id") + 1
    next_return = max_id(db, "replacement_return_requests", "request_id") + 1

    status_weights = [
        ("PLACED", .05), ("CONFIRMED", .12), ("CANCELLED", .08),
        ("SHIPPED", .10), ("DELIVERED", .56), ("RETURNED", .07), ("RTO", .02)
    ]
    for offset in range(count):
        order_id = start + offset
        ordered_at = date_time()
        final_status = random.choices(
            [x[0] for x in status_weights], [x[1] for x in status_weights], k=1
        )[0]
        payment_mode = random.choices(["PREPAID", "COD"], [0.68, 0.32], k=1)[0]

        # One order can contain 1-3 products, including products from multiple sellers.
        order_marketplace = random.randint(1, 5)
        marketplace_listings = listings_by_marketplace.get(order_marketplace, [])
        if not marketplace_listings:
            raise RuntimeError(f"No active listings for marketplace_id={order_marketplace}.")
        selected = random.sample(marketplace_listings, k=min(random.randint(1, 3), len(marketplace_listings)))
        order_item_ids = []
        order_total = 0.0
        for listing in selected:
            listing_id, seller_id, product_id, marketplace_id, unit_price, cost_price = listing
            qty = random.randint(1, 3)
            line_total = round(float(unit_price) * qty, 2)
            seller_cost = round(float(cost_price) * qty, 2)
            item_id = next_item
            next_item += 1
            order_item_ids.append(item_id)
            order_total += line_total
            item_rows.append((
                item_id, order_id, listing_id, seller_id, product_id, qty,
                float(unit_price), line_total, seller_cost, ordered_at
            ))
        order_total = round(order_total, 2)
        quality_flags = []
        if random.random() < cfg.SCENARIO_RATES["order_item_total_mismatch"]:
            order_total = round(order_total * random.choice([.98, 1.02]), 2)
            quality_flags.append("ITEM_TOTAL_MISMATCH")
        if payment_mode == "PREPAID":
            payment_status = random.choices(["PAID", "FAILED", "PENDING"], [.91, .06, .03], k=1)[0]
        else:
            payment_status = "PENDING"
        if final_status == "CANCELLED" and payment_mode == "COD":
            payment_status = "NOT_REQUIRED"

        delivery_at = None
        replacement_expiry = None
        if final_status in ("DELIVERED", "RETURNED"):
            delivery_at = ordered_at + timedelta(days=random.randint(1, 8))
            replacement_expiry = delivery_at + timedelta(days=7)

        customer_id = random.randint(1, customers)
        address_id = customer_id
        if random.random() < DIRTY_RATES["null"]:
            address_id = None
            quality_flags.append("MISSING_ADDRESS")
        order_quality_flag = "|".join(quality_flags) or None
        marketplace_id = int(selected[0][3])
        order_rows.append((
            order_id, customer_id, marketplace_id, address_id, ordered_at,
            final_status, payment_mode, payment_status, order_total,
            delivery_at, replacement_expiry, ordered_at, order_quality_flag
        ))

        # Status history follows a valid chronological path to the final status.
        path = {
            "PLACED": ["PLACED"],
            "CONFIRMED": ["PLACED", "CONFIRMED"],
            "CANCELLED": ["PLACED", "CONFIRMED", "CANCELLED"],
            "SHIPPED": ["PLACED", "CONFIRMED", "SHIPPED"],
            "DELIVERED": ["PLACED", "CONFIRMED", "SHIPPED", "DELIVERED"],
            "RETURNED": ["PLACED", "CONFIRMED", "SHIPPED", "DELIVERED", "RETURNED"],
            "RTO": ["PLACED", "CONFIRMED", "SHIPPED", "RTO"],
        }[final_status]
        event_at = ordered_at
        for state in path:
            if state == "PLACED":
                event_at = ordered_at
            elif state == "CONFIRMED":
                event_at = ordered_at + timedelta(hours=random.randint(1, 6))
            elif state == "SHIPPED":
                event_at = ordered_at + timedelta(hours=random.randint(6, 24))
            elif state == "DELIVERED":
                event_at = delivery_at
            elif state == "RETURNED":
                event_at = delivery_at + timedelta(days=random.randint(1, 7))
            elif state == "RTO":
                event_at = ordered_at + timedelta(days=random.randint(3, 6))
            history_rows.append((
                next_history, order_id, state, event_at,
                f"Order lifecycle event: {state}"
            ))
            next_history += 1

        # Returns/replacements only follow delivery; one item is selected from this order.
        if final_status == "RETURNED" or (final_status == "DELIVERED" and random.random() < .12):
            request_type = "RETURN" if final_status == "RETURNED" else (
                "REPLACEMENT" if random.random() < .30 else "RETURN"
            )
            request_status = "APPROVED" if final_status == "RETURNED" else random.choices(
                ["REQUESTED", "APPROVED", "REJECTED"], [.25, .60, .15], k=1
            )[0]
            return_rows.append((
                next_return, order_id, random.choice(order_item_ids), request_type,
                random.choice(["DAMAGED", "WRONG_ITEM", "SIZE_ISSUE", "NOT_AS_DESCRIBED"]),
                request_status, delivery_at + timedelta(days=random.randint(1, 6))
            ))
            next_return += 1

    insert_parquet(db, "orders",
        ["order_id","customer_id","marketplace_id","address_id","order_date","order_status",
         "payment_mode","payment_status","total_amount","actual_delivery_date",
         "replacement_window_expiry_date","created_at","data_quality_flag"],
        order_rows, "orders")
    insert_parquet(db, "order_items",
        ["order_item_id","order_id","listing_id","seller_id","product_id","quantity",
         "unit_price","line_total","seller_cost_total","created_at"],
        item_rows, "order_items")
    insert_parquet(db, "order_status_history",
        ["history_id","order_id","new_status","changed_at","remarks"],
        history_rows, "order_history")
    insert_parquet(db, "replacement_return_requests",
        ["request_id","order_id","order_item_id","request_type","reason","request_status","requested_at"],
        return_rows, "returns")

    print(f"OMS generated {len(order_rows):,} orders, {len(item_rows):,} order items, "
          f"{len(history_rows):,} status events and {len(return_rows):,} return/replacement requests.")
