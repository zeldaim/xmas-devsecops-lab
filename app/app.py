"""Gift Wishlist API for the "Santa's Secure Workshop" lab.

A deliberately small Flask app so the lab can focus on container and infrastructure security.
Endpoints:
  GET  /health          -> liveness check (no DB)
  GET  /wishes          -> list wishes
  POST /wishes          -> add a wish: {"child": "...", "gift": "..."}

The DB password is read from DB_PASSWORD_FILE when it is set (secure variant),
otherwise from DB_PASSWORD (insecure variant).
"""
import os

import psycopg2
from flask import Flask, jsonify, request

app = Flask(__name__)


def _db_password() -> str:
    path = os.environ.get("DB_PASSWORD_FILE")
    if path:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    return os.environ.get("DB_PASSWORD", "")


def _conn():
    return psycopg2.connect(
        host=os.environ.get("DB_HOST", "db"),
        dbname=os.environ.get("DB_NAME", "workshop"),
        user=os.environ.get("DB_USER", "elf"),
        password=_db_password(),
        connect_timeout=3,
    )


def _init_db() -> None:
    with _conn() as c, c.cursor() as cur:
        cur.execute(
            "CREATE TABLE IF NOT EXISTS wishes ("
            " id SERIAL PRIMARY KEY,"
            " child VARCHAR(50) NOT NULL,"
            " gift VARCHAR(100) NOT NULL)"
        )


@app.get("/health")
def health():
    return jsonify(status="ok")


@app.get("/wishes")
def list_wishes():
    with _conn() as c, c.cursor() as cur:
        cur.execute("SELECT id, child, gift FROM wishes ORDER BY id")
        rows = cur.fetchall()
    return jsonify([{"id": r[0], "child": r[1], "gift": r[2]} for r in rows])


@app.post("/wishes")
def add_wish():
    body = request.get_json(silent=True) or {}
    child = str(body.get("child", "")).strip()
    gift = str(body.get("gift", "")).strip()
    if not (0 < len(child) <= 50 and 0 < len(gift) <= 100):
        return jsonify(error="child (1-50 chars) and gift (1-100 chars) are required"), 400
    with _conn() as c, c.cursor() as cur:
        # Parameterized query: never build SQL with string formatting.
        cur.execute("INSERT INTO wishes (child, gift) VALUES (%s, %s) RETURNING id", (child, gift))
        new_id = cur.fetchone()[0]
    return jsonify(id=new_id, child=child, gift=gift), 201


if os.environ.get("INIT_DB", "1") == "1":
    try:
        _init_db()
    except psycopg2.OperationalError:
        # DB may still be starting; the table is created on the next container restart.
        pass

if __name__ == "__main__":
    # Only the insecure variant runs this way (Flask dev server, debug on).
    app.run(host="0.0.0.0", port=5000, debug=os.environ.get("FLASK_DEBUG") == "1")
