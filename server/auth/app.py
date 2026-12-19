"""Doves phone sign-in service.

1. The app sends a phone number:   POST /auth/phone/start  {"phone": "+9647501234567", "channel": "whatsapp"}
2. Twilio Verify sends a code by WhatsApp (or SMS).
3. The app sends the code back:    POST /auth/phone/check  {"phone": "...", "code": "123456"}
4. If it is right, this service returns a short-lived token. The app logs in to
   Synapse with it ("org.matrix.login.jwt"); Synapse creates the account the first time.

Phone numbers are never used as Matrix usernames: each number gets a random
username, and only a keyed hash of the number is stored.
"""

import hashlib
import hmac
import os
import re
import secrets
import sqlite3
import threading
import time

import httpx
import jwt
from fastapi import FastAPI, HTTPException, Request
from pydantic import BaseModel

TWILIO_ACCOUNT_SID = os.environ.get("TWILIO_ACCOUNT_SID", "")
TWILIO_AUTH_TOKEN = os.environ.get("TWILIO_AUTH_TOKEN", "")
TWILIO_VERIFY_SID = os.environ.get("TWILIO_VERIFY_SID", "")
JWT_SECRET = os.environ["JWT_SECRET"]
PHONE_HASH_SECRET = os.environ["PHONE_HASH_SECRET"].encode()
# Optional: fixed test numbers that skip Twilio (for your own testing and for
# app store reviewers). Format: "+9647000000001:123456,+9647000000002:654321"
TEST_NUMBERS = dict(
    pair.split(":", 1) for pair in os.environ.get("TEST_NUMBERS", "").split(",") if ":" in pair
)
DATA_DIR = os.environ.get("DATA_DIR", ".")

PHONE_RE = re.compile(r"^\+[1-9]\d{7,14}$")
CODE_RE = re.compile(r"^\d{4,10}$")

app = FastAPI(title="Doves sign-in", docs_url=None, redoc_url=None)
_db_lock = threading.Lock()
_db = sqlite3.connect(os.path.join(DATA_DIR, "doves-auth.db"), check_same_thread=False)
_db.executescript(
    """
    CREATE TABLE IF NOT EXISTS users (
        phone_hash TEXT PRIMARY KEY,
        localpart  TEXT UNIQUE NOT NULL,
        created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS attempts (
        key TEXT NOT NULL,
        at  INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS attempts_key ON attempts(key, at);
    """
)


def phone_hash(phone: str) -> str:
    return hmac.new(PHONE_HASH_SECRET, phone.encode(), hashlib.sha256).hexdigest()


def rate_limit(key: str, limit: int, window_s: int) -> None:
    """Allow at most `limit` events for `key` in the last `window_s` seconds."""
    now = int(time.time())
    with _db_lock:
        _db.execute("DELETE FROM attempts WHERE at < ?", (now - 86400,))
        (count,) = _db.execute(
            "SELECT COUNT(*) FROM attempts WHERE key = ? AND at > ?", (key, now - window_s)
        ).fetchone()
        if count >= limit:
            raise HTTPException(429, "Too many tries. Please wait a little and try again.")
        _db.execute("INSERT INTO attempts (key, at) VALUES (?, ?)", (key, now))
        _db.commit()


def localpart_for(phone: str) -> tuple[str, bool]:
    """Return (username, is_new) for this phone number."""
    h = phone_hash(phone)
    with _db_lock:
        row = _db.execute("SELECT localpart FROM users WHERE phone_hash = ?", (h,)).fetchone()
        if row:
            return row[0], False
        while True:
            lp = "u" + secrets.token_hex(6)
            try:
                _db.execute(
                    "INSERT INTO users (phone_hash, localpart, created_at) VALUES (?, ?, ?)",
                    (h, lp, int(time.time())),
                )
                _db.commit()
                return lp, True
            except sqlite3.IntegrityError:
                continue


def client_ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


def twilio_configured() -> bool:
    return bool(TWILIO_ACCOUNT_SID and TWILIO_AUTH_TOKEN and TWILIO_VERIFY_SID)


async def twilio(path: str, data: dict) -> dict:
    url = f"https://verify.twilio.com/v2/Services/{TWILIO_VERIFY_SID}/{path}"
    async with httpx.AsyncClient(timeout=15) as http:
        res = await http.post(url, data=data, auth=(TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN))
    body = res.json() if res.headers.get("content-type", "").startswith("application/json") else {}
    if res.status_code >= 400:
        # 60200 = invalid number, 60203 = too many attempts, 60205 = SMS not supported for landlines
        code = body.get("code")
        if code == 60200:
            raise HTTPException(400, "That phone number doesn't look right.")
        if code in (60202, 60203):
            raise HTTPException(429, "Too many tries. Please wait a little and try again.")
        if code == 20404 and path == "VerificationCheck":
            raise HTTPException(400, "That code has expired. Ask for a new one.")
        raise HTTPException(502, "Couldn't send the code right now. Please try again.")
    return body


class StartBody(BaseModel):
    phone: str
    channel: str = "whatsapp"


class CheckBody(BaseModel):
    phone: str
    code: str


@app.get("/auth/health")
def health():
    return {"ok": True, "twilio": twilio_configured()}


@app.post("/auth/phone/start")
async def start(body: StartBody, request: Request):
    phone = body.phone.strip().replace(" ", "")
    if not PHONE_RE.match(phone):
        raise HTTPException(400, "That phone number doesn't look right.")
    if body.channel not in ("whatsapp", "sms"):
        raise HTTPException(400, "Unknown channel.")
    rate_limit("ip:" + client_ip(request), 20, 3600)
    rate_limit("start:" + phone_hash(phone), 1, 30)
    rate_limit("start:" + phone_hash(phone), 5, 3600)
    if phone in TEST_NUMBERS:
        return {"ok": True, "channel": body.channel}
    if not twilio_configured():
        raise HTTPException(503, "Phone sign-in isn't set up on this server yet.")
    await twilio("Verifications", {"To": phone, "Channel": body.channel})
    return {"ok": True, "channel": body.channel}


@app.post("/auth/phone/check")
async def check(body: CheckBody, request: Request):
    phone = body.phone.strip().replace(" ", "")
    code = body.code.strip()
    if not PHONE_RE.match(phone) or not CODE_RE.match(code):
        raise HTTPException(400, "Wrong code. Check it and try again.")
    rate_limit("ip:" + client_ip(request), 30, 3600)
    rate_limit("check:" + phone_hash(phone), 8, 600)

    if phone in TEST_NUMBERS:
        approved = hmac.compare_digest(code, TEST_NUMBERS[phone])
    else:
        if not twilio_configured():
            raise HTTPException(503, "Phone sign-in isn't set up on this server yet.")
        result = await twilio("VerificationCheck", {"To": phone, "Code": code})
        approved = result.get("status") == "approved"
    if not approved:
        raise HTTPException(400, "Wrong code. Check it and try again.")

    localpart, is_new = localpart_for(phone)
    now = int(time.time())
    token = jwt.encode(
        {"sub": localpart, "iss": "doves-auth", "iat": now, "exp": now + 120},
        JWT_SECRET,
        algorithm="HS256",
    )
    return {"token": token, "new_user": is_new}
