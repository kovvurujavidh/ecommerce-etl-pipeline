"""
Generate synthetic raw e-commerce exports (CSV) for the ETL & ELT pipeline.

The generated data deliberately includes realistic data-quality issues that the
pipeline in sql/ is designed to handle:
  * duplicate order rows (same order_id exported twice)
  * missing customer_id values
  * zero / negative quantities
  * missing order dates
  * mixed date formats (YYYY-MM-DD and DD/MM/YYYY)
  * inconsistent category casing in the product master
  * returns pointing to orders that do not exist

Usage:  python scripts/generate_sample_data.py
Output: data/raw/*.csv
"""
import csv
import random
from datetime import date, timedelta
from pathlib import Path

random.seed(42)

OUT = Path(__file__).resolve().parents[1] / "data" / "raw"
OUT.mkdir(parents=True, exist_ok=True)

N_CUSTOMERS = 5000
N_PRODUCTS = 500
N_ORDERS = 100000
N_RETURNS = 3500

START = date(2024, 1, 1)
END = date(2025, 12, 31)

FIRST = ["Aarav", "Vivaan", "Aditya", "Arjun", "Reyansh", "Ishaan", "Kabir", "Ananya",
         "Diya", "Saanvi", "Myra", "Aadhya", "Riya", "Sneha", "Priya", "Neha", "Rahul",
         "Rohan", "Karan", "Vikram", "Meera", "Kavya", "Arjun", "Zoya", "Aisha", "Daniel",
         "Emily", "John", "Sarah", "Michael"]
LAST = ["Sharma", "Verma", "Patel", "Reddy", "Nair", "Iyer", "Gupta", "Singh", "Kumar",
        "Das", "Banerjee", "Rao", "Choudhary", "Mehta", "Joshi", "Khan", "Smith", "Johnson",
        "Brown", "Davis"]

CITIES = [("Hyderabad", "TS"), ("Chennai", "TN"), ("Bengaluru", "KA"), ("Mumbai", "MH"),
          ("Delhi", "DL"), ("Pune", "MH"), ("Kolkata", "WB"), ("Jaipur", "RJ"),
          ("Coimbatore", "TN"), ("Vijayawada", "AP"), ("Visakhapatnam", "AP"),
          ("Austin", "TX"), ("London", "LON"), ("Singapore", "SG")]

CATEGORIES = {
    "Electronics": ["Wireless Earbuds", "Bluetooth Speaker", "Power Bank", "Smart Watch",
                     "USB-C Cable", "Webcam", "Mechanical Keyboard", "Noise-Cancelling Headphones"],
    "Clothing": ["Cotton T-Shirt", "Denim Jeans", "Hoodie", "Sneakers", "Chino Shorts",
                 "Windbreaker Jacket", "Summer Dress", "Wool Scarf"],
    "Home & Kitchen": ["Stainless Steel Bottle", "Non-Stick Pan", "Storage Box Set",
                       "LED Desk Lamp", "Memory Foam Pillow", "Chef Knife", "Rice Cooker"],
    "Sports": ["Yoga Mat", "Dumbbell Set", "Badminton Racket", "Cricket Bat",
               "Running Shoes", "Skipping Rope", "Football"],
    "Books": ["Atomic Habits", "The Lean Startup", "Deep Work", "Thinking Fast and Slow",
              "Atomic Habits", "Rich Dad Poor Dad", "The Psychology of Money"],
    "Beauty": ["Vitamin C Serum", "Sunscreen SPF 50", "Hair Dryer", "Beard Trimmer",
               "Moisturizer Cream", "Perfume Mist"],
}

PAYMENTS = ["UPI", "Credit Card", "Debit Card", "Net Banking", "COD", "Wallet"]
CHANNELS = ["Website", "Mobile App", "Marketplace", "Retail Store"]
SHIP = ["Delivered", "In Transit", "Cancelled", "Returned"]
REASONS = ["Damaged on arrival", "Wrong item delivered", "Size does not fit",
           "Changed my mind", "Better price elsewhere", "Product not as described", "Late delivery"]


def rand_date() -> date:
    return START + timedelta(days=random.randint(0, (END - START).days))


def fmt_date(d: date) -> str:
    """70% ISO format, 30% DD/MM/YYYY - mirrors mixed-format real-world exports."""
    if random.random() < 0.70:
        return d.isoformat()
    return d.strftime("%d/%m/%Y")


# ---------------------------------------------------------------- customers
customers = []
emails = set()
for cid in range(1, N_CUSTOMERS + 1):
    name = f"{random.choice(FIRST)} {random.choice(LAST)}"
    handle = f"user{cid}"
    email = f"{handle}@example.com"
    emails.add(email)
    city, state = random.choice(CITIES)
    reg = rand_date()
    customers.append([f"C{cid:05d}", name, email, city, state, reg.isoformat()])

# ---------------------------------------------------------------- products
products = []
pid = 0
for category, names in CATEGORIES.items():
    for _ in range(N_PRODUCTS // len(CATEGORIES)):
        pid += 1
        name = f"{random.choice(names)} {pid}"          # unique-ish name
        cat = category.lower() if random.random() < 0.08 else category   # inconsistent casing
        price = round(random.uniform(99, 9999) / 100) * 100
        cost = round(price * random.uniform(0.45, 0.8))
        products.append([f"P{pid:04d}", name, cat, f"{price:.2f}", f"{cost:.2f}"])

# ---------------------------------------------------------------- orders
orders = []
for i in range(1, N_ORDERS + 1):
    cust = f"C{random.randint(1, N_CUSTOMERS):05d}"
    if random.random() < 0.0004:                         # missing customer id
        cust = ""
    prod = random.choice(products)
    qty = random.choices([1, 2, 3, 4, 5], weights=[45, 28, 15, 8, 4])[0]
    if random.random() < 00.25 / 100:                    # bad quantities (validation targets)
        qty = random.choice([0, -1, -3])
    odate = rand_date()
    if random.random() < 0.00015:                        # missing date
        odate_s = ""
    else:
        odate_s = fmt_date(odate)
    orders.append([
        f"O{i:06d}", odate_s, cust, prod[0], qty, prod[3],
        random.choice([0, 0, 0, 5, 10, 15, 20, 25]),
        random.choice(PAYMENTS), random.choice(CHANNELS), random.choice(SHIP),
    ])

# duplicate export rows (same order_id re-extracted)
dupes = [row[:] for row in random.sample(orders, 40)]
orders.extend(dupes)
random.shuffle(orders)

# ---------------------------------------------------------------- returns
valid_order_ids = [row[0] for row in orders]
returns = []
for i in range(1, N_RETURNS + 1):
    if i <= 12:                                          # orphan returns (no matching order)
        oid = f"O{999999 + i:06d}"
    else:
        oid = random.choice(valid_order_ids)
    rdate = rand_date()
    returns.append([
        f"R{i:05d}", oid, fmt_date(rdate), random.choice(REASONS),
        f"{random.uniform(199, 9999):.2f}",
    ])

# ---------------------------------------------------------------- write CSVs
def write(name, header, rows):
    path = OUT / name
    with path.open("w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(header)
        w.writerows(rows)
    print(f"{path.name:15s} {len(rows):>7,} rows")


write("customers.csv",
      ["customer_id", "customer_name", "email", "city", "state", "registration_date"],
      customers)
write("products.csv",
      ["product_id", "product_name", "category", "unit_price", "cost_price"],
      products)
write("orders.csv",
      ["order_id", "order_date", "customer_id", "product_id", "quantity",
       "unit_price", "discount_pct", "payment_method", "channel", "shipping_status"],
      orders)
write("returns.csv",
      ["return_id", "order_id", "return_date", "reason", "refund_amount"],
      returns)

total = len(customers) + len(products) + len(orders) + len(returns)
print(f"{'TOTAL':15s} {total:>7,} raw records")
