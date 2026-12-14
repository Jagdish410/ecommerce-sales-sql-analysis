"""
Generates a synthetic e-commerce dataset (reproducible, seeded) and writes CSVs to ./data.
Tables: customers, products, orders, order_items
Intentionally includes a few messy records (duplicates, nulls, cancelled orders)
so the data-quality checks in sql/02_data_quality_checks.sql have something to find.
"""
import csv
import os
import random
from datetime import date, timedelta

random.seed(42)
OUT = os.path.join(os.path.dirname(__file__), "data")
os.makedirs(OUT, exist_ok=True)

N_CUSTOMERS = 3000
N_ORDERS = 9000
START, END = date(2024, 1, 1), date(2025, 12, 31)
SIGNUP_END = date(2024, 3, 31)  # most customers exist early so growth is realistic

CITIES = [
    ("Mumbai", "Maharashtra"), ("Delhi", "Delhi"), ("Bengaluru", "Karnataka"),
    ("Hyderabad", "Telangana"), ("Chennai", "Tamil Nadu"), ("Pune", "Maharashtra"),
    ("Ahmedabad", "Gujarat"), ("Rajkot", "Gujarat"), ("Kolkata", "West Bengal"),
    ("Jaipur", "Rajasthan"),
]
CITY_WEIGHTS = [14, 14, 14, 10, 9, 9, 8, 4, 10, 8]
CHANNELS = ["Organic Search", "Paid Ads", "Social Media", "Email", "Referral"]
CHANNEL_WEIGHTS = [30, 25, 20, 15, 10]

CATALOG = {
    "Electronics": [("Wireless Earbuds", 2499), ("Smart Watch", 5999), ("Power Bank", 1499),
                    ("Bluetooth Speaker", 3299), ("Phone Case", 399), ("USB-C Cable", 299)],
    "Fashion": [("Running Shoes", 2999), ("Denim Jacket", 2199), ("Cotton T-Shirt", 599),
                ("Backpack", 1299), ("Sunglasses", 899)],
    "Home & Kitchen": [("Air Fryer", 6499), ("Mixer Grinder", 3499), ("Bed Sheet Set", 1199),
                       ("Water Bottle", 449), ("Cookware Set", 4299)],
    "Beauty": [("Face Serum", 799), ("Sunscreen SPF50", 499), ("Perfume", 1899), ("Hair Dryer", 1599)],
    "Books": [("SQL Handbook", 649), ("Data Science Guide", 899), ("Fiction Bestseller", 349)],
}
PAY_METHODS = ["UPI", "Credit Card", "Debit Card", "Net Banking", "Cash on Delivery"]
PAY_WEIGHTS = [45, 20, 15, 8, 12]
STATUSES = ["Delivered", "Cancelled", "Returned"]
STATUS_WEIGHTS = [88, 7, 5]


def rand_date(a, b):
    return a + timedelta(days=random.randint(0, (b - a).days))


# ---- customers ----
customers = []
for cid in range(1, N_CUSTOMERS + 1):
    city, state = random.choices(CITIES, CITY_WEIGHTS)[0]
    signup = rand_date(START, SIGNUP_END) if random.random() < 0.7 else rand_date(START, date(2025, 10, 31))
    customers.append({
        "customer_id": cid,
        "first_name": f"Customer{cid}",
        "city": city,
        "state": state,
        "signup_date": signup.isoformat(),
        "acquisition_channel": random.choices(CHANNELS, CHANNEL_WEIGHTS)[0],
        "age": random.randint(18, 60),
    })
# messy data: some missing cities
for c in random.sample(customers, 15):
    c["city"] = ""

# ---- products ----
products, pid = [], 1
for cat, items in CATALOG.items():
    for name, price in items:
        cost = round(price * random.uniform(0.45, 0.7), 2)
        products.append({"product_id": pid, "product_name": name, "category": cat,
                         "unit_price": price, "unit_cost": cost})
        pid += 1

# ---- orders + items ----
# Purchase propensity: Pareto-like (few heavy buyers) and better for Referral/Email
CHAN_BOOST = {"Referral": 1.6, "Email": 1.3, "Organic Search": 1.0, "Social Media": 0.8, "Paid Ads": 0.7}
weights = [random.paretovariate(1.6) * CHAN_BOOST[c["acquisition_channel"]] for c in customers]
orders, items = [], []
oid, item_id = 1, 1
for _ in range(N_ORDERS):
    cust = random.choices(customers, weights)[0]
    signup = date.fromisoformat(cust["signup_date"])
    order_date = rand_date(signup, END)
    status = random.choices(STATUSES, STATUS_WEIGHTS)[0]
    discount = random.choice([0, 0, 0, 5, 10, 15, 20])
    orders.append({
        "order_id": oid,
        "customer_id": cust["customer_id"],
        "order_date": order_date.isoformat(),
        "status": status,
        "payment_method": random.choices(PAY_METHODS, PAY_WEIGHTS)[0],
        "discount_pct": discount,
    })
    for _ in range(random.choices([1, 2, 3, 4], [55, 28, 12, 5])[0]):
        p = random.choice(products)
        items.append({
            "order_item_id": item_id,
            "order_id": oid,
            "product_id": p["product_id"],
            "quantity": random.choices([1, 2, 3], [78, 16, 6])[0],
            "unit_price": p["unit_price"],
        })
        item_id += 1
    oid += 1

# extra seasonality: duplicate-free boost by re-dating some orders into Oct-Dec
for o in random.sample(orders, 1500):
    d = date.fromisoformat(o["order_date"])
    new_year = d.year
    new = date(new_year, random.choice([10, 11, 12]), random.randint(1, 28))
    signup = date.fromisoformat(customers[o["customer_id"] - 1]["signup_date"])
    if new >= signup and new <= END:
        o["order_date"] = new.isoformat()

# messy data: a few duplicated order rows
dups = random.sample(orders, 10)
for d in dups:
    orders.append(dict(d))


def write(name, rows):
    path = os.path.join(OUT, f"{name}.csv")
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=rows[0].keys())
        w.writeheader()
        w.writerows(rows)
    print(f"{name}.csv: {len(rows):,} rows")


write("customers", customers)
write("products", products)
write("orders", orders)
write("order_items", items)
