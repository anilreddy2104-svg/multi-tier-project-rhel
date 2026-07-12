from flask import Flask, jsonify
import pymysql
import os

app = Flask(__name__)

DB_HOST = os.environ.get("DB_HOST", "127.0.0.1")
DB_USER = os.environ.get("DB_USER", "appuser")
DB_PASS = os.environ.get("DB_PASS", "StrongPass123!")
DB_NAME = os.environ.get("DB_NAME", "studentdb")

def get_connection():
    return pymysql.connect(host=DB_HOST, user=DB_USER, password=DB_PASS,
                            database=DB_NAME, cursorclass=pymysql.cursors.DictCursor)

@app.route("/health")
def health():
    return jsonify({"status": "ok", "tier": "app"})

@app.route("/students")
def students():
    conn = get_connection()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT id, name, course FROM students")
            rows = cur.fetchall()
        return jsonify(rows)
    finally:
        conn.close()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
