"""Doves phone sign-in service.

1. The app sends a phone number:   POST /auth/phone/start  {"phone": "+9647501234567", "channel": "whatsapp"}
2. This service makes a 6-digit code and sends it through OTPIQ (WhatsApp first, SMS
   if that fails; or SMS only), or through Meta's WhatsApp Cloud API if OTPIQ isn't set.
3. The app sends the code back:    POST /auth/phone/check  {"phone": "...", "code": "123456"}
4. If it is right, this service returns a short-lived token. The app logs in to
   Synapse with it ("org.matrix.login.jwt"); Synapse creates the account the first time.

Phone numbers are never used as Matrix usernames: each number gets a random
username, and only keyed hashes of numbers and codes are stored.
SMS codes are sent by Firebase from the app; the app then sends Firebase's
proof to POST /auth/firebase. send_sms() is where an Iraqi SMS provider could go later.
"""

import hashlib
import hmac
import logging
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

log = logging.getLogger("doves-auth")

WHATSAPP_TOKEN = os.environ.get("WHATSAPP_TOKEN", "")
WHATSAPP_PHONE_NUMBER_ID = os.environ.get("WHATSAPP_PHONE_NUMBER_ID", "")
WHATSAPP_TEMPLATE = os.environ.get("WHATSAPP_TEMPLATE") or "doves_code"
WHATSAPP_TEMPLATE_LANG = os.environ.get("WHATSAPP_TEMPLATE_LANG") or "en_US"
WHATSAPP_API_VERSION = os.environ.get("WHATSAPP_API_VERSION") or "v23.0"
JWT_SECRET = os.environ["JWT_SECRET"]
PHONE_HASH_SECRET = os.environ["PHONE_HASH_SECRET"].encode()
# Optional: fixed test numbers that skip WhatsApp (for your own testing and for
# app store reviewers). Format: "+9647000000001:123456,+9647000000002:654321"
TEST_NUMBERS = dict(
    pair.split(":", 1) for pair in os.environ.get("TEST_NUMBERS", "").split(",") if ":" in pair
)
DATA_DIR = os.environ.get("DATA_DIR", ".")
# OTPIQ (otpiq.com, Iraqi) sends the codes by WhatsApp with SMS backup, or by SMS only.
OTPIQ_API_KEY = os.environ.get("OTPIQ_API_KEY", "")
OTPIQ_SENDER_ID = os.environ.get("OTPIQ_SENDER_ID", "")  # optional, once approved by OTPIQ
# Firebase sends SMS codes from the app. Put your Firebase project ID here to accept them.
FIREBASE_PROJECT_ID = os.environ.get("FIREBASE_PROJECT_ID", "")
_firebase_keys = jwt.PyJWKClient(
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
    cache_keys=True,
    lifespan=3600,
)

CODE_TTL_S = 10 * 60
MAX_CODE_TRIES = 5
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
    CREATE TABLE IF NOT EXISTS codes (
        phone_hash TEXT PRIMARY KEY,
        code_hash  TEXT NOT NULL,
        expires_at INTEGER NOT NULL,
        tries      INTEGER NOT NULL DEFAULT 0
    );
    """
)


def keyed_hash(value: str) -> str:
    return hmac.new(PHONE_HASH_SECRET, value.encode(), hashlib.sha256).hexdigest()


def phone_hash(phone: str) -> str:
    return keyed_hash(phone)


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


def new_code(phone: str) -> str:
    code = f"{secrets.randbelow(1_000_000):06d}"
    h = phone_hash(phone)
    with _db_lock:
        _db.execute(
            "INSERT OR REPLACE INTO codes (phone_hash, code_hash, expires_at, tries) VALUES (?, ?, ?, 0)",
            (h, keyed_hash(h + ":" + code), int(time.time()) + CODE_TTL_S),
        )
        _db.commit()
    return code


def code_is_right(phone: str, code: str) -> bool:
    h = phone_hash(phone)
    with _db_lock:
        row = _db.execute(
            "SELECT code_hash, expires_at, tries FROM codes WHERE phone_hash = ?", (h,)
        ).fetchone()
        if not row:
            raise HTTPException(400, "That code has expired. Ask for a new one.")
        code_hash, expires_at, tries = row
        if expires_at < time.time() or tries >= MAX_CODE_TRIES:
            _db.execute("DELETE FROM codes WHERE phone_hash = ?", (h,))
            _db.commit()
            raise HTTPException(400, "That code has expired. Ask for a new one.")
        if hmac.compare_digest(code_hash, keyed_hash(h + ":" + code)):
            _db.execute("DELETE FROM codes WHERE phone_hash = ?", (h,))
            _db.commit()
            return True
        _db.execute("UPDATE codes SET tries = tries + 1 WHERE phone_hash = ?", (h,))
        _db.commit()
        return False


def client_ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


def otpiq_configured() -> bool:
    return bool(OTPIQ_API_KEY)


async def send_otpiq(phone: str, code: str, channel: str) -> None:
    """Send the code through OTPIQ: WhatsApp first then SMS, or SMS only."""
    payload = {
        "phoneNumber": phone.lstrip("+"),
        "smsType": "verification",
        "verificationCode": code,
        "provider": "sms" if channel == "sms" else "whatsapp-sms",
    }
    if OTPIQ_SENDER_ID:
        payload["senderId"] = OTPIQ_SENDER_ID
    async with httpx.AsyncClient(timeout=20) as http:
        res = await http.post(
            "https://api.otpiq.com/api/sms",
            json=payload,
            headers={"Authorization": f"Bearer {OTPIQ_API_KEY}", "Accept": "application/json"},
        )
    if res.status_code >= 400:
        try:
            body = res.json()
        except ValueError:
            body = {}
        log.warning("OTPIQ send failed: %s %s", res.status_code, body)
        if res.status_code == 429:
            raise HTTPException(429, "Too many codes are being sent right now. Please try again soon.")
        if res.status_code == 400:
            raise HTTPException(400, "That phone number doesn't look right.")
        raise HTTPException(502, "Couldn't send the code right now. Please try again.")


def whatsapp_configured() -> bool:
    return bool(WHATSAPP_TOKEN and WHATSAPP_PHONE_NUMBER_ID)


async def send_whatsapp(phone: str, code: str) -> None:
    url = f"https://graph.facebook.com/{WHATSAPP_API_VERSION}/{WHATSAPP_PHONE_NUMBER_ID}/messages"
    payload = {
        "messaging_product": "whatsapp",
        "to": phone.lstrip("+"),
        "type": "template",
        "template": {
            "name": WHATSAPP_TEMPLATE,
            "language": {"code": WHATSAPP_TEMPLATE_LANG},
            "components": [
                {"type": "body", "parameters": [{"type": "text", "text": code}]},
                {
                    "type": "button",
                    "sub_type": "url",
                    "index": "0",
                    "parameters": [{"type": "text", "text": code}],
                },
            ],
        },
    }
    async with httpx.AsyncClient(timeout=15) as http:
        res = await http.post(url, json=payload, headers={"Authorization": f"Bearer {WHATSAPP_TOKEN}"})
    if res.status_code >= 400:
        try:
            err = res.json().get("error", {})
        except ValueError:
            err = {}
        log.warning("WhatsApp send failed: %s %s", res.status_code, err)
        code_ = err.get("code")
        if code_ in (131026, 131030, 131009):
            raise HTTPException(400, "This number isn't on WhatsApp, or it can't get messages right now.")
        if code_ in (130429, 131048, 131056, 80007):
            raise HTTPException(429, "Too many codes are being sent right now. Please try again soon.")
        raise HTTPException(502, "Couldn't send the code right now. Please try again.")


async def send_sms(phone: str, code: str) -> None:
    # Connect an Iraqi SMS provider here later.
    raise HTTPException(503, "SMS codes aren't available yet. Please use WhatsApp.")


class StartBody(BaseModel):
    phone: str
    channel: str = "whatsapp"


class CheckBody(BaseModel):
    phone: str
    code: str


class FirebaseBody(BaseModel):
    id_token: str


def doves_token(phone: str) -> dict:
    """Give the app a 2-minute token that Synapse accepts for this phone's account."""
    localpart, is_new = localpart_for(phone)
    now = int(time.time())
    token = jwt.encode(
        {"sub": localpart, "iss": "doves-auth", "iat": now, "exp": now + 120},
        JWT_SECRET,
        algorithm="HS256",
    )
    return {"token": token, "new_user": is_new}


@app.post("/auth/firebase")
def firebase_sign_in(body: FirebaseBody, request: Request):
    """The app signed in to Firebase with an SMS code; check Firebase's proof (ID token)."""
    if not FIREBASE_PROJECT_ID:
        raise HTTPException(503, "SMS sign-in isn't set up on this server yet.")
    rate_limit("ip:" + client_ip(request), 30, 3600)
    try:
        key = _firebase_keys.get_signing_key_from_jwt(body.id_token)
        claims = jwt.decode(
            body.id_token,
            key.key,
            algorithms=["RS256"],
            audience=FIREBASE_PROJECT_ID,
            issuer=f"https://securetoken.google.com/{FIREBASE_PROJECT_ID}",
            options={"require": ["exp", "iat", "sub"]},
            leeway=60,
        )
    except Exception:
        raise HTTPException(401, "Couldn't sign in. Please try again.")
    phone = claims.get("phone_number") or ""
    signed_in_by = (claims.get("firebase") or {}).get("sign_in_provider")
    if signed_in_by != "phone" or not PHONE_RE.match(phone):
        raise HTTPException(401, "Couldn't sign in. Please try again.")
    return doves_token(phone)


@app.get("/auth/health")
def health():
    return {
        "ok": True,
        "otpiq": otpiq_configured(),
        "whatsapp_meta": whatsapp_configured(),
        "firebase_sms": bool(FIREBASE_PROJECT_ID),
    }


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
    if otpiq_configured():
        await send_otpiq(phone, new_code(phone), body.channel)
        return {"ok": True, "channel": body.channel}
    if body.channel == "sms":
        await send_sms(phone, "")
    if not whatsapp_configured():
        raise HTTPException(503, "Phone sign-in isn't set up on this server yet.")
    await send_whatsapp(phone, new_code(phone))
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
        approved = code_is_right(phone, code)
    if not approved:
        raise HTTPException(400, "Wrong code. Check it and try again.")
    return doves_token(phone)
