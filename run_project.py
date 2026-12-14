"""
One-command runner:  python run_project.py
1) generates CSVs  2) builds ecommerce.db (SQLite)  3) loads data
4) runs data-quality checks  5) runs every analysis query and prints results
Only needs Python 3 (sqlite3 is built in).
"""
import csv
import os
import re
import sqlite3
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, "ecommerce.db")


def run_script(con, path):
    with open(path, encoding="utf-8") as f:
        con.executescript(f.read())


def load_csv(con, table, csv_name, columns):
    with open(os.path.join(HERE, "data", csv_name), encoding="utf-8") as f:
        rows = [tuple(r[c] if r[c] != "" else None for c in columns) for r in csv.DictReader(f)]
    ph = ",".join("?" * len(columns))
    con.executemany(f"INSERT INTO {table} ({','.join(columns)}) VALUES ({ph})", rows)


def print_query(con, title, sql):
    cur = con.execute(sql)
    cols = [d[0] for d in cur.description]
    rows = cur.fetchall()
    print(f"\n=== {title} ===")
    widths = [max(len(str(c)), *(len(str(r[i])) for r in rows)) if rows else len(c) for i, c in enumerate(cols)]
    print("  ".join(c.ljust(w) for c, w in zip(cols, widths)))
    print("  ".join("-" * w for w in widths))
    for r in rows:
        print("  ".join(str(v).ljust(w) for v, w in zip(r, widths)))


def split_queries(text):
    """Split an analysis file into (title, sql) blocks at '-- Qn.' comment headers."""
    parts = re.split(r"(?m)^-- (Q\d+\..*?)-*\s*$", text)
    out = []
    for i in range(1, len(parts), 2):
        out.append((parts[i].strip(), parts[i + 1].strip()))
    return out


def main():
    subprocess.run([sys.executable, os.path.join(HERE, "generate_data.py")], check=True)
    if os.path.exists(DB):
        os.remove(DB)
    con = sqlite3.connect(DB)
    run_script(con, os.path.join(HERE, "01_schema.sql"))
    load_csv(con, "customers", "customers.csv",
             ["customer_id", "first_name", "city", "state", "signup_date", "acquisition_channel", "age"])
    load_csv(con, "products", "products.csv",
             ["product_id", "product_name", "category", "unit_price", "unit_cost"])
    load_csv(con, "orders_raw", "orders.csv",
             ["order_id", "customer_id", "order_date", "status", "payment_method", "discount_pct"])
    load_csv(con, "order_items", "order_items.csv",
             ["order_item_id", "order_id", "product_id", "quantity", "unit_price"])
    con.commit()

    run_script(con, os.path.join(HERE, "02_data_quality_checks.sql"))
    with open(os.path.join(HERE, "03_business_analysis.sql"), encoding="utf-8") as f:
        for title, sql in split_queries(f.read()):
            print_query(con, title, sql.rstrip(";"))
    con.close()
    print(f"\nDone. Database saved to {DB}")


if __name__ == "__main__":
    main()
