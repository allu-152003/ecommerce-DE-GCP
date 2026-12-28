"""Run business-level integrity checks against the four generated SQL Server databases."""
from loaders.bulk_loader import connect

CHECKS = [
    ("OMS header vs item totals", """
        SELECT COUNT_BIG(*) FROM dbo.orders o
        OUTER APPLY (SELECT SUM(oi.line_total) item_total
                     FROM ecommerce_oms_db.dbo.order_items oi
                     WHERE oi.order_id=o.order_id) x
        WHERE ABS(ISNULL(o.total_amount,0)-ISNULL(x.item_total,0)) > 0.01
    """),
    ("Prepaid orders without any payment transaction", """
        SELECT COUNT_BIG(*) FROM dbo.orders o
        WHERE o.payment_mode='PREPAID'
          AND NOT EXISTS (SELECT 1 FROM ecommerce_payment_db.dbo.payment_transactions p
                          WHERE p.order_id=o.order_id)
    """),
    ("Gateway success while OMS is not PAID", """
        SELECT COUNT_BIG(*) FROM ecommerce_payment_db.dbo.payment_transactions p
        JOIN dbo.orders o ON o.order_id=p.order_id
        WHERE p.transaction_status='SUCCESS' AND o.payment_status<>'PAID'
    """),
    ("Successful gateway payments with missing UTR", """
        SELECT COUNT_BIG(*) FROM ecommerce_payment_db.dbo.payment_transactions
        WHERE transaction_status='SUCCESS' AND utr_no IS NULL
    """),
    ("Orders with duplicate successful payment transactions", """
        SELECT COUNT_BIG(*) FROM (
            SELECT order_id FROM ecommerce_payment_db.dbo.payment_transactions
            WHERE transaction_status='SUCCESS'
            GROUP BY order_id HAVING COUNT_BIG(*)>1
        ) d
    """),
    ("Refund total greater than order total", """
        SELECT COUNT_BIG(*) FROM (
            SELECT r.order_id,SUM(r.refund_amount) refund_total
            FROM ecommerce_payment_db.dbo.refunds r
            GROUP BY r.order_id
        ) x JOIN dbo.orders o ON o.order_id=x.order_id
        WHERE x.refund_total > o.total_amount + 0.01
    """),
    ("COD payment/logistics expected amount mismatch", """
        SELECT COUNT_BIG(*) FROM ecommerce_payment_db.dbo.cod_collection_records p
        JOIN ecommerce_logistics_db.dbo.cod_collections l ON l.order_id=p.order_id
        WHERE ABS(p.expected_amount-l.expected_amount) > 0.01
    """),
    ("Duplicate refund orders", """
        SELECT COUNT_BIG(*) FROM (
            SELECT order_id FROM ecommerce_payment_db.dbo.refunds
            GROUP BY order_id HAVING COUNT_BIG(*)>1
        ) d
    """),
    ("COD remittance greater than collection", """
        SELECT COUNT_BIG(*) FROM ecommerce_logistics_db.dbo.cod_remittances r
        JOIN ecommerce_logistics_db.dbo.cod_collections c ON c.collection_id=r.collection_id
        WHERE r.remitted_amount > c.collected_amount + 0.01
    """),
    ("Cancelled orders with forward shipment", """
        SELECT COUNT_BIG(*) FROM dbo.orders o
        JOIN ecommerce_warehouse_db.dbo.shipments s ON s.order_id=o.order_id
        WHERE o.order_status='CANCELLED'
    """),
    ("Negative inventory quantities", """
        SELECT COUNT_BIG(*) FROM ecommerce_warehouse_db.dbo.inventory
        WHERE available_quantity<0 OR reserved_quantity<0 OR damaged_quantity<0
    """),
    ("Seller settlement batch arithmetic variance", """
        SELECT COUNT_BIG(*) FROM ecommerce_payment_db.dbo.seller_settlement_batches
        WHERE ABS(net_payable-(gross_amount-commission_amount-fee_amount-
                  tax_deduction_amount-refund_adjustment)) > 0.02
    """),
    ("Seller payout greater than batch payable", """
        SELECT COUNT_BIG(*) FROM ecommerce_payment_db.dbo.seller_payout_transactions p
        JOIN ecommerce_payment_db.dbo.seller_settlement_batches b ON b.settlement_id=p.settlement_id
        WHERE b.net_payable >= 0 AND p.payout_amount > b.net_payable + 0.02
    """),
]


def main():
    conn = connect("ecommerce_oms_db")
    cur = conn.cursor()
    print("BUSINESS DATA VALIDATION")
    print("=" * 72)
    for label, sql in CHECKS:
        cur.execute(sql)
        count = int(cur.fetchone()[0])
        print(f"{label}: {count:,}")
    cur.execute("SELECT COUNT_BIG(*) FROM dbo.orders")
    print(f"Total OMS orders: {int(cur.fetchone()[0]):,}")
    conn.close()
    print("\\nNote: non-zero results can be intentional scenarios; inspect the matching records.")


if __name__ == "__main__":
    main()
